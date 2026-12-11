import AppKit
import SwiftUI

// A non-interactive child panel avoids translucent native tooltip backgrounds
// and does not steal focus or mouse events from the underlying controls.
private final class HelpAnchor: NSView {
    var message = ""
    private var tracking: NSTrackingArea?
    private var pending: DispatchWorkItem?
    private var panel: NSPanel?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event: NSEvent) {
        hideHelp()
        guard !message.isEmpty else { return }
        let task = DispatchWorkItem { [weak self] in self?.showHelp() }
        pending = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: task)
    }
    override func mouseExited(with event: NSEvent) { hideHelp() }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        hideHelp()
        NotificationCenter.default.removeObserver(self)
        if let newWindow {
            for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification, NSWindow.willMoveNotification, NSWindow.didResizeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(windowChanged(_:)), name: name, object: newWindow)
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }
    @objc private func windowChanged(_ notification: Notification) { hideHelp() }
    func hideHelp() {
        pending?.cancel(); pending = nil
        if let panel {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
            self.panel = nil
        }
    }
    private func showHelp() {
        guard let window, window.isVisible, window.isKeyWindow, !message.isEmpty,
              bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
        let anchor = window.convertToScreen(convert(bounds, to: nil))
        guard let screen = window.screen ?? NSScreen.main else { return }
        let available = screen.visibleFrame
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let maxWidth = min(340.0, available.width - 32)
        guard maxWidth > 80 else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let measured = (message as NSString).boundingRect(with: NSSize(width: maxWidth - 28, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes)
        let width = min(maxWidth, max(110, ceil(measured.width) + 32))
        let height = max(40, ceil(measured.height) + 28)
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.ignoresMouseEvents = true; p.hidesOnDeactivate = true; p.isReleasedWhenClosed = false
        let background = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor(srgbRed: 0.075, green: 0.10, blue: 0.15, alpha: 1).cgColor
        background.layer?.cornerRadius = 9
        background.layer?.borderWidth = 1.5
        background.layer?.borderColor = NSColor(srgbRed: 0.42, green: 0.70, blue: 1, alpha: 1).cgColor
        let label = NSTextField(wrappingLabelWithString: message)
        label.font = font; label.textColor = .white; label.isSelectable = false
        label.frame = NSRect(x: 14, y: 10, width: width - 28, height: height - 20)
        background.addSubview(label); p.contentView = background
        let x = min(max(anchor.minX, available.minX + 8), available.maxX - width - 8)
        let below = anchor.minY - height - 7
        let y = below >= available.minY + 8 ? below : min(anchor.maxY + 7, available.maxY - height - 8)
        p.setFrameOrigin(NSPoint(x: x, y: y))
        window.addChildWindow(p, ordered: .above)
        p.orderFront(nil); panel = p
    }
    deinit { pending?.cancel(); NotificationCenter.default.removeObserver(self) }
}
private struct HelpTrackingView: NSViewRepresentable {
    let message: String
    func makeNSView(context: Context) -> HelpAnchor { let v = HelpAnchor(); v.message = message; return v }
    func updateNSView(_ nsView: HelpAnchor, context: Context) {
        if nsView.message != message { nsView.hideHelp(); nsView.message = message }
    }
    static func dismantleNSView(_ nsView: HelpAnchor, coordinator: ()) { nsView.hideHelp() }
}
extension View {
    func contrastHelp(_ message: String) -> some View {
        self.background(HelpTrackingView(message: message)).accessibilityHint(Text(message))
    }
}
