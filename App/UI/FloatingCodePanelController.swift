import AppKit
import ApplicationServices
import SwiftUI

private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingCodePanelController {
    private var panel: NonActivatingPanel?
    private var dismissTask: Task<Void, Never>?
    private var presentationID: UInt = 0

    func show(
        event: VerificationCodeEvent,
        timeout: TimeInterval,
        onCopy: @escaping () -> Void,
        onFill: @escaping () -> Void
    ) {
        presentationID &+= 1
        let activeID = presentationID
        dismissTask?.cancel()

        let anchor = Self.focusedInputAnchor()
        let arrowEdge: PopoverArrowEdge
        if let anchor {
            let belowFits = anchor.inputFrame.minY - 68 >= anchor.screen.visibleFrame.minY + 8
            arrowEdge = belowFits ? .top : .bottom
        } else {
            arrowEdge = .none
        }

        let contentView = FloatingCodeView(
            event: event,
            arrowEdge: arrowEdge,
            onCopy: onCopy,
            onFill: { [weak self] in
                onFill()
                self?.dismiss()
            },
            onClose: { [weak self] in
                self?.dismiss()
            }
        )

        let hostingView = NSHostingView(rootView: contentView)
        hostingView.setFrameSize(hostingView.fittingSize)

        let panel = self.panel ?? makePanel()
        panel.contentView = hostingView
        panel.setContentSize(hostingView.fittingSize)

        positionPanel(panel, anchor: anchor, arrowEdge: arrowEdge)
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }

        self.panel = panel

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard !Task.isCancelled, let self, self.presentationID == activeID else { return }
            self.dismiss()
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil

        guard let panel else { return }
        let closingID = presentationID
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak panel] in
            Task { @MainActor in
                guard let self, self.presentationID == closingID else { return }
                panel?.orderOut(nil)
            }
        })
    }

    private func makePanel() -> NonActivatingPanel {
        let panel = NonActivatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 216, height: 56),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        return panel
    }

    private static let supportedInputRoles: Set<String> = [
        "AXTextField",
        "AXSecureTextField",
        "AXComboBox",
        "AXSearchField",
        "AXTextArea",
    ]

    private static func focusedInputAnchor() -> (inputFrame: CGRect, screen: NSScreen)? {
        guard let inputFrame = focusedInputFrameInAppKitCoordinates(),
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(inputFrame) }) ?? NSScreen.main,
              inputFrame.height <= 160,
              inputFrame.width <= screen.visibleFrame.width * 0.8 else {
            return nil
        }
        return (inputFrame, screen)
    }

    static func hasFocusedTextInput() -> Bool {
        focusedInputAnchor() != nil
    }

    private func positionPanel(
        _ panel: NSPanel,
        anchor: (inputFrame: CGRect, screen: NSScreen)?,
        arrowEdge: PopoverArrowEdge
    ) {
        if let anchor, arrowEdge != .none {
            let visible = anchor.screen.visibleFrame
            let spacing: CGFloat = 4
            var x = anchor.inputFrame.minX
            var y: CGFloat
            if arrowEdge == .top {
                y = anchor.inputFrame.minY - panel.frame.height - spacing
            } else {
                y = anchor.inputFrame.maxY + spacing
            }
            x = min(max(x, visible.minX + 8), visible.maxX - panel.frame.width - 8)
            y = min(max(y, visible.minY + 8), visible.maxY - panel.frame.height - 8)
            panel.setFrameOrigin(NSPoint(x: x, y: y))
            return
        }

        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let visibleFrame = screen?.visibleFrame else { return }
        let margin: CGFloat = 18
        let origin = NSPoint(
            x: visibleFrame.maxX - panel.frame.width - margin,
            y: visibleFrame.maxY - panel.frame.height - margin
        )
        panel.setFrameOrigin(origin)
    }

    private static func focusedInputFrameInAppKitCoordinates() -> CGRect? {
        guard PermissionManager.hasAccessibilityAccess(prompt: false) else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        ) == .success, let focusedRef else {
            return nil
        }
        guard CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else { return nil }
        let focusedElement = unsafeBitCast(focusedRef, to: AXUIElement.self)

        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focusedElement, kAXRoleAttribute as CFString, &roleRef) == .success,
              let role = roleRef as? String,
              Self.supportedInputRoles.contains(role) else {
            return nil
        }

        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focusedElement, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(focusedElement, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }

        var origin = CGPoint.zero
        var size = CGSize.zero
        let posValue = unsafeBitCast(posRef, to: AXValue.self)
        let sizeValue = unsafeBitCast(sizeRef, to: AXValue.self)
        guard AXValueGetValue(posValue, .cgPoint, &origin),
              AXValueGetValue(sizeValue, .cgSize, &size),
              size.width > 0, size.height > 0 else {
            return nil
        }

        // Convert Accessibility top-left coordinates to AppKit bottom-left coordinates using primary screen height.
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
        let appKitY = primaryHeight - origin.y - size.height
        return CGRect(x: origin.x, y: appKitY, width: size.width, height: size.height)
    }
}
