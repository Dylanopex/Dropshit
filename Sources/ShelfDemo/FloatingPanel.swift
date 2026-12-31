import AppKit
import Quartz
import SwiftUI

final class FloatingPanel<Content: View>: NSPanel, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private static var expandedMinSize: NSSize { NSSize(width: 360, height: 260) }
    private static var expandedMaxSize: NSSize { NSSize(width: 900, height: 900) }

    init(contentRect: NSRect, @ViewBuilder content: () -> Content) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovable = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false

        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        animationBehavior = .utilityWindow

        let root = NSView(frame: contentRect)
        root.wantsLayer = true
        root.layer?.cornerRadius = 22
        root.layer?.cornerCurve = .continuous
        root.layer?.masksToBounds = true

        let hosting = FirstMouseHostingView(
            rootView: FloatingPanelContent(content: content)
        )
        hosting.translatesAutoresizingMaskIntoConstraints = false

        if #available(macOS 26.0, *) {
            // Native macOS 26 Tahoe Liquid Glass surface. Content must be
            // assigned to `contentView` so AppKit applies legibility and
            // rim treatments inside the glass material.
            let glass = NSGlassEffectView()
            glass.cornerRadius = 22
            glass.style = .regular
            glass.tintColor = NSColor(white: 0.08, alpha: 0.35)
            glass.appearance = NSAppearance(named: .darkAqua)
            glass.translatesAutoresizingMaskIntoConstraints = false
            glass.contentView = hosting

            root.addSubview(glass)
            NSLayoutConstraint.activate([
                glass.topAnchor.constraint(equalTo: root.topAnchor),
                glass.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                glass.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                glass.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            ])
        } else {
            let blur = NSVisualEffectView()
            blur.material = .sidebar
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.isEmphasized = false
            blur.appearance = NSAppearance(named: .vibrantDark)
            blur.translatesAutoresizingMaskIntoConstraints = false

            root.addSubview(blur)
            root.addSubview(hosting)

            NSLayoutConstraint.activate([
                blur.topAnchor.constraint(equalTo: root.topAnchor),
                blur.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                blur.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                blur.bottomAnchor.constraint(equalTo: root.bottomAnchor),

                hosting.topAnchor.constraint(equalTo: root.topAnchor),
                hosting.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                hosting.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                hosting.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            ])
        }

        contentView = root
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Enables or disables manual window resizing so collapsed pills and
    /// docked tabs cannot be stretched into distorted shapes.
    func setResizable(_ enabled: Bool) {
        if enabled {
            if !styleMask.contains(.resizable) {
                styleMask.insert(.resizable)
            }
            minSize = Self.expandedMinSize
            maxSize = Self.expandedMaxSize
        } else {
            if styleMask.contains(.resizable) {
                styleMask.remove(.resizable)
            }
            minSize = NSSize(width: 0, height: 0)
            maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    // MARK: - QLPreviewPanelController

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        QuickLookController.shared.acceptsPreviewPanelControl(panel)
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        QuickLookController.shared.beginPreviewPanelControl(panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        QuickLookController.shared.endPreviewPanelControl(panel)
    }

    // MARK: - QLPreviewPanelDataSource (forwarding)

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        QuickLookController.shared.numberOfPreviewItems(in: panel)
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        QuickLookController.shared.previewPanel(panel, previewItemAt: index)
    }
}

/// Hosting view that delivers the first click even when the panel isn't key.
/// Without this, clicks on a non-key `.nonactivatingPanel` only bring the panel
/// to key state and the underlying SwiftUI view never sees the event.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct FloatingPanelContent<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ZStack {
            if #unavailable(macOS 26.0) {
                // Flat darkening wash — uniform top to bottom.
                Color.black.opacity(0.20)
                    .allowsHitTesting(false)

                // Subtle even stroke — no top-weighted gradient.
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }

            // No padding here — each shelf view applies its own margin so
            // that compact states (e.g. docked) can fill the panel edge-to-
            // edge and accept drops across the full visible surface.
            content
        }
        .ignoresSafeArea()
    }
}
