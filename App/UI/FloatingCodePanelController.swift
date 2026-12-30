import AppKit
import ApplicationServices
import os
import SwiftUI

private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

enum AnchorKind: Equatable, Sendable {
    case caret
    case inputField
    case mouse
    case fallback
}

struct FocusKey: Equatable, Sendable {
    let pid: pid_t
    let elementHash: CFHashCode
    let role: String
}

struct FloatingAnchor: Sendable {
    let kind: AnchorKind
    let rect: CGRect
    let screenVisibleFrame: CGRect
    let focusKey: FocusKey?
}

struct FocusedInputProbeSnapshot: Sendable {
    let targetPID: pid_t?
    let isEligibleForAutoInput: Bool
    let floatingAnchor: FloatingAnchor?
}

private struct ScreenSnapshot: Sendable {
    let frame: CGRect
    let visibleFrame: CGRect
}

private struct AppSnapshot: Sendable {
    let pid: pid_t
    let bundleIdentifier: String?
    let launchDate: Date?
}

private struct EnhancedAXAppKey: Hashable, Sendable {
    let pid: pid_t
    let launchDate: Date?
}

private struct AccessibilityProbeContext: Sendable {
    let frontmostApp: AppSnapshot?
    let screens: [ScreenSnapshot]
    let primaryScreenHeight: CGFloat?
    let alreadyEnhancedKeys: Set<EnhancedAXAppKey>
}

private enum EnhancedAXOutcome: Sendable {
    case enabled
    case unsupported
    case failed
}

private struct AccessibilityProbeResult: Sendable {
    let snapshot: FocusedInputProbeSnapshot
    let newlyEnhancedKey: EnhancedAXAppKey?
    let needsPostEnhanceRetry: Bool
}

private struct PanelPlacement {
    let origin: NSPoint
    let arrowOffsetFromLeading: CGFloat
}

@MainActor
final class FloatingCodePanelController: NSObject, NSWindowDelegate {
    private static let defaultArrowOffsetFromLeading: CGFloat = 28
    private static let panelSpacingFromAnchor: CGFloat = 4
    private static let screenEdgePadding: CGFloat = 8
    private static let fallbackCornerMargin: CGFloat = 18
    private static let mouseOffsetX: CGFloat = 12
    private static let mouseOffsetBelowY: CGFloat = 12
    private static let mouseOffsetAboveY: CGFloat = 16
    private static let followIntervalNanoseconds: UInt64 = 250_000_000
    private static let followMoveDistanceThreshold: CGFloat = 36
    private static let hoverLockPadding: CGFloat = 10
    private static let maxEnhancedAXAppCount = 64
    nonisolated private static let axMessagingTimeout: Float = 0.15
    nonisolated private static let maxCompactInputHeight: CGFloat = 160
    nonisolated private static let maxAutoInputWidthRatio: CGFloat = 0.80
    nonisolated private static let maxCompactInputWidthRatio: CGFloat = 0.85
    nonisolated private static let caretFieldTolerance: CGFloat = 12
    nonisolated private static let postEnhanceRetryDelayNanoseconds: UInt64 = 75_000_000
    nonisolated private static let axProbeQueue = DispatchQueue(
        label: "com.slippinstudio.Sesame.ax-probe",
        qos: .userInitiated
    )

    nonisolated private static let supportedInputRoles: Set<String> = [
        "AXTextField",
        "AXSecureTextField",
        "AXComboBox",
        "AXSearchField",
        "AXTextArea",
    ]

    nonisolated private static let nonEditableRoles: Set<String> = [
        "AXStaticText",
        "AXHeading",
        "AXImage",
        "AXLink",
        "AXCheckBox",
        "AXRadioButton",
        "AXSlider",
        "AXIncrementor",
        "AXPopUpButton",
        "AXScrollBar",
        "AXSplitter",
        "AXDisclosureTriangle",
        "AXColorWell",
        "AXButton",
        "AXTabGroup",
        "AXRadioGroup",
    ]

    nonisolated private static let chromiumBrowserBundleIDs: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.beta",
        "com.google.Chrome.canary",
        "com.google.Chrome.dev",
        "company.thebrowser.Browser",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi",
        "org.chromium.Chromium",
    ]

    nonisolated private static let electronAppBundleIDs: Set<String> = [
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92",
        "com.hnc.Discord",
        "com.tinyspeck.slackmacgap",
        "com.bytedance.feishu",
        "com.larksuite.Lark",
    ]

    private static var enhancedAXApps: Set<EnhancedAXAppKey> = []

    private var panel: NonActivatingPanel?
    private var dismissTask: Task<Void, Never>?
    private var followTask: Task<Void, Never>?
    private var probeTask: Task<Void, Never>?
    private var isObservingWorkspace = false
    private var isFollowProbeInFlight = false
    private var presentationID: UInt = 0
    private var probeGeneration: UInt = 0
    private var moveAnimationGeneration: UInt = 0
    private var isProgrammaticMove = false
    private var hasUserDraggedPanel = false
    private var currentEvent: VerificationCodeEvent?
    private var currentOnCopy: (() -> Void)?
    private var currentOnFill: (() -> Void)?
    private var currentIsFrontmostAppIgnored: (@MainActor () -> Bool)?
    private var currentArrowEdge: PopoverArrowEdge = .none
    private var currentArrowOffset: CGFloat = FloatingCodePanelController.defaultArrowOffsetFromLeading
    private var lastAnchor: FloatingAnchor?

    func show(
        event: VerificationCodeEvent,
        timeout: TimeInterval,
        initialAnchor: FloatingAnchor? = nil,
        isFrontmostAppIgnored: @escaping @MainActor () -> Bool = { false },
        onCopy: @escaping () -> Void,
        onFill: @escaping () -> Void
    ) {
        presentationID &+= 1
        let activeID = presentationID
        stopActiveTasks()

        currentEvent = event
        currentOnCopy = onCopy
        currentOnFill = onFill
        currentIsFrontmostAppIgnored = isFrontmostAppIgnored
        hasUserDraggedPanel = false

        let anchor = initialAnchor ?? Self.resolveFallbackAnchor()
        let panel = self.panel ?? makePanel()
        self.panel = panel

        let provisionalSize = panel.frame.size.width > 0 ? panel.frame.size : CGSize(width: 216, height: 56)
        let provisionalEdge = Self.arrowEdge(for: anchor, panelHeight: provisionalSize.height)
        let provisionalPlacement = Self.panelPlacement(
            for: anchor,
            panelSize: provisionalSize,
            arrowEdge: provisionalEdge
        )
        applyContent(
            to: panel,
            event: event,
            arrowEdge: provisionalEdge,
            arrowOffsetFromLeading: provisionalPlacement.arrowOffsetFromLeading,
            onCopy: onCopy,
            onFill: onFill
        )

        var resolvedEdge = Self.arrowEdge(for: anchor, panelHeight: panel.frame.height)
        var resolvedPlacement = Self.panelPlacement(
            for: anchor,
            panelSize: panel.frame.size,
            arrowEdge: resolvedEdge
        )
        if resolvedEdge != provisionalEdge
            || abs(resolvedPlacement.arrowOffsetFromLeading - provisionalPlacement.arrowOffsetFromLeading) > 0.5 {
            applyContent(
                to: panel,
                event: event,
                arrowEdge: resolvedEdge,
                arrowOffsetFromLeading: resolvedPlacement.arrowOffsetFromLeading,
                onCopy: onCopy,
                onFill: onFill
            )
            resolvedEdge = Self.arrowEdge(for: anchor, panelHeight: panel.frame.height)
            resolvedPlacement = Self.panelPlacement(
                for: anchor,
                panelSize: panel.frame.size,
                arrowEdge: resolvedEdge
            )
        }

        currentArrowEdge = resolvedEdge
        currentArrowOffset = resolvedPlacement.arrowOffsetFromLeading
        lastAnchor = anchor

        setPanelOrigin(panel, origin: resolvedPlacement.origin, animated: false)

        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }

        startSmartFollowing(activeID: activeID)

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard !Task.isCancelled, let self, self.presentationID == activeID else { return }
            self.dismiss()
        }
    }

    func dismiss() {
        stopActiveTasks()
        currentEvent = nil
        currentOnCopy = nil
        currentOnFill = nil
        currentIsFrontmostAppIgnored = nil
        lastAnchor = nil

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

    func windowDidMove(_ notification: Notification) {
        guard let panel, panel.isVisible, !isProgrammaticMove else { return }
        // Ignore system-initiated repositioning (e.g., Dock/display changes); lock only on real left-button drags.
        guard (NSEvent.pressedMouseButtons & 1) != 0 else { return }
        hasUserDraggedPanel = true
    }

    static func probeCurrentInput() async -> FocusedInputProbeSnapshot {
        guard PermissionManager.hasAccessibilityAccess(prompt: false) else {
            return FocusedInputProbeSnapshot(
                targetPID: nil,
                isEligibleForAutoInput: false,
                floatingAnchor: nil
            )
        }
        let context = makeProbeContext()
        let result = await runAXProbe(context: context)
        recordEnhancedAXApp(result.newlyEnhancedKey)
        return result.snapshot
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
        panel.delegate = self
        return panel
    }

    private func applyContent(
        to panel: NSPanel,
        event: VerificationCodeEvent,
        arrowEdge: PopoverArrowEdge,
        arrowOffsetFromLeading: CGFloat,
        onCopy: @escaping () -> Void,
        onFill: @escaping () -> Void
    ) {
        let contentView = FloatingCodeView(
            event: event,
            arrowEdge: arrowEdge,
            arrowOffsetFromLeading: arrowOffsetFromLeading,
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
        let fittingSize = hostingView.fittingSize
        hostingView.setFrameSize(fittingSize)

        let wasProgrammatic = isProgrammaticMove
        isProgrammaticMove = true
        panel.contentView = hostingView
        panel.setContentSize(fittingSize)
        panel.invalidateShadow()
        isProgrammaticMove = wasProgrammatic
    }

    private func stopActiveTasks() {
        dismissTask?.cancel()
        dismissTask = nil
        followTask?.cancel()
        followTask = nil
        probeTask?.cancel()
        probeTask = nil
        probeGeneration &+= 1
        isFollowProbeInFlight = false
        if isObservingWorkspace {
            NSWorkspace.shared.notificationCenter.removeObserver(
                self,
                name: NSWorkspace.didActivateApplicationNotification,
                object: nil
            )
            isObservingWorkspace = false
        }
    }

    private func startSmartFollowing(activeID: UInt) {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleWorkspaceAppActivation(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        isObservingWorkspace = true

        followTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.followIntervalNanoseconds)
                guard !Task.isCancelled, let self, self.presentationID == activeID else { return }
                self.scheduleFollowCheck(activeID: activeID)
            }
        }
    }

    @objc private func handleWorkspaceAppActivation(_ notification: Notification) {
        // Invalidate any in-flight probe from the previous app so stale coordinates cannot pull the panel back.
        probeTask?.cancel()
        probeTask = nil
        probeGeneration &+= 1
        isFollowProbeInFlight = false
        scheduleFollowCheck(activeID: presentationID)
    }

    private func scheduleFollowCheck(activeID: UInt) {
        guard presentationID == activeID,
              !isFollowProbeInFlight,
              let panel,
              panel.isVisible,
              !hasUserDraggedPanel,
              currentIsFrontmostAppIgnored?() != true,
              PermissionManager.hasAccessibilityAccess(prompt: false) else {
            return
        }

        let paddedFrame = panel.frame.insetBy(dx: -Self.hoverLockPadding, dy: -Self.hoverLockPadding)
        if NSMouseInRect(NSEvent.mouseLocation, paddedFrame, false) {
            return
        }

        let context = Self.makeProbeContext()
        guard let expectedPID = context.frontmostApp?.pid else { return }
        probeGeneration &+= 1
        let generation = probeGeneration
        isFollowProbeInFlight = true
        probeTask = Task { @MainActor [weak self] in
            let result = await Self.runAXProbe(context: context)
            guard let self else { return }
            Self.recordEnhancedAXApp(result.newlyEnhancedKey)
            guard self.probeGeneration == generation else { return }
            self.isFollowProbeInFlight = false
            guard !Task.isCancelled,
                  self.presentationID == activeID,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == expectedPID,
                  let newAnchor = result.snapshot.floatingAnchor,
                  newAnchor.focusKey?.pid == expectedPID else {
                return
            }
            self.applyFollowAnchor(newAnchor, activeID: activeID)
        }
    }

    private func applyFollowAnchor(_ newAnchor: FloatingAnchor, activeID: UInt) {
        guard presentationID == activeID,
              let panel,
              panel.isVisible,
              !hasUserDraggedPanel,
              currentIsFrontmostAppIgnored?() != true,
              let event = currentEvent,
              let onCopy = currentOnCopy,
              let onFill = currentOnFill else {
            return
        }

        let paddedFrame = panel.frame.insetBy(dx: -Self.hoverLockPadding, dy: -Self.hoverLockPadding)
        if NSMouseInRect(NSEvent.mouseLocation, paddedFrame, false) {
            return
        }

        if let previous = lastAnchor, !Self.shouldFollow(from: previous, to: newAnchor) {
            return
        }

        var nextArrowEdge = Self.arrowEdge(for: newAnchor, panelHeight: panel.frame.height)
        var nextPlacement = Self.panelPlacement(
            for: newAnchor,
            panelSize: panel.frame.size,
            arrowEdge: nextArrowEdge
        )

        if nextArrowEdge != currentArrowEdge
            || abs(nextPlacement.arrowOffsetFromLeading - currentArrowOffset) > 0.5 {
            let appliedEdge = nextArrowEdge
            let appliedOffset = nextPlacement.arrowOffsetFromLeading
            applyContent(
                to: panel,
                event: event,
                arrowEdge: appliedEdge,
                arrowOffsetFromLeading: appliedOffset,
                onCopy: onCopy,
                onFill: onFill
            )
            nextArrowEdge = Self.arrowEdge(for: newAnchor, panelHeight: panel.frame.height)
            nextPlacement = Self.panelPlacement(
                for: newAnchor,
                panelSize: panel.frame.size,
                arrowEdge: nextArrowEdge
            )
            if nextArrowEdge != appliedEdge
                || abs(nextPlacement.arrowOffsetFromLeading - appliedOffset) > 0.5 {
                applyContent(
                    to: panel,
                    event: event,
                    arrowEdge: nextArrowEdge,
                    arrowOffsetFromLeading: nextPlacement.arrowOffsetFromLeading,
                    onCopy: onCopy,
                    onFill: onFill
                )
                nextPlacement = Self.panelPlacement(
                    for: newAnchor,
                    panelSize: panel.frame.size,
                    arrowEdge: nextArrowEdge
                )
            }
            currentArrowEdge = nextArrowEdge
            currentArrowOffset = nextPlacement.arrowOffsetFromLeading
        }

        lastAnchor = newAnchor

        if Self.distance(from: panel.frame.origin, to: nextPlacement.origin) < 2 {
            return
        }

        setPanelOrigin(panel, origin: nextPlacement.origin, animated: true)
    }

    private func setPanelOrigin(_ panel: NSPanel, origin: NSPoint, animated: Bool) {
        moveAnimationGeneration &+= 1
        let generation = moveAnimationGeneration
        isProgrammaticMove = true

        let targetFrame = NSRect(origin: origin, size: panel.frame.size)
        if !animated {
            // Explicitly override any in-flight implicit frame animation from a previous move.
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                panel.animator().setFrame(targetFrame, display: true)
            }
            isProgrammaticMove = false
            return
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(targetFrame, display: true)
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.moveAnimationGeneration == generation else { return }
                self.isProgrammaticMove = false
            }
        })
    }

    private static func makeProbeContext() -> AccessibilityProbeContext {
        let frontmost = NSWorkspace.shared.frontmostApplication.map {
            AppSnapshot(
                pid: $0.processIdentifier,
                bundleIdentifier: $0.bundleIdentifier,
                launchDate: $0.launchDate
            )
        }
        let screens = NSScreen.screens.map {
            ScreenSnapshot(frame: $0.frame, visibleFrame: $0.visibleFrame)
        }
        let primaryHeight = screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? screens.first?.frame.height
        return AccessibilityProbeContext(
            frontmostApp: frontmost,
            screens: screens,
            primaryScreenHeight: primaryHeight,
            alreadyEnhancedKeys: enhancedAXApps
        )
    }

    private static func recordEnhancedAXApp(_ key: EnhancedAXAppKey?) {
        guard let key else { return }
        if enhancedAXApps.count >= maxEnhancedAXAppCount {
            enhancedAXApps = enhancedAXApps.filter { existing in
                guard let running = NSRunningApplication(processIdentifier: existing.pid) else { return false }
                return running.launchDate == existing.launchDate
            }
        }
        enhancedAXApps.insert(key)
    }

    private static func shouldFollow(from previous: FloatingAnchor, to next: FloatingAnchor) -> Bool {
        if previous.kind == .mouse || previous.kind == .fallback {
            return true
        }
        if previous.focusKey != next.focusKey
            || previous.kind != next.kind
            || previous.screenVisibleFrame != next.screenVisibleFrame {
            return true
        }
        return distance(from: previous.rect.origin, to: next.rect.origin) > followMoveDistanceThreshold
    }

    private static func distance(from a: CGPoint, to b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    private static func resolveFallbackAnchor() -> FloatingAnchor {
        let mouseLocation = NSEvent.mouseLocation
        if let mouseScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) {
            let mouseRect = CGRect(origin: mouseLocation, size: CGSize(width: 1, height: 1))
            return FloatingAnchor(
                kind: .mouse,
                rect: mouseRect,
                screenVisibleFrame: mouseScreen.visibleFrame,
                focusKey: nil
            )
        }

        let fallbackScreen = NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = fallbackScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        return FloatingAnchor(
            kind: .fallback,
            rect: CGRect(x: visibleFrame.maxX, y: visibleFrame.maxY, width: 0, height: 0),
            screenVisibleFrame: visibleFrame,
            focusKey: nil
        )
    }

    private static func arrowEdge(for anchor: FloatingAnchor, panelHeight: CGFloat) -> PopoverArrowEdge {
        switch anchor.kind {
        case .caret, .inputField:
            let belowFits = anchor.rect.minY - panelHeight - panelSpacingFromAnchor
                >= anchor.screenVisibleFrame.minY + screenEdgePadding
            return belowFits ? .top : .bottom
        case .mouse, .fallback:
            return .none
        }
    }

    private static func panelPlacement(
        for anchor: FloatingAnchor,
        panelSize: CGSize,
        arrowEdge: PopoverArrowEdge
    ) -> PanelPlacement {
        let visible = anchor.screenVisibleFrame

        let rawX: CGFloat
        let rawY: CGFloat
        let desiredArrowTargetX: CGFloat?

        switch anchor.kind {
        case .caret:
            rawX = anchor.rect.minX - defaultArrowOffsetFromLeading
            desiredArrowTargetX = anchor.rect.minX
            if arrowEdge == .top {
                rawY = anchor.rect.minY - panelSize.height - panelSpacingFromAnchor
            } else {
                rawY = anchor.rect.maxY + panelSpacingFromAnchor
            }

        case .inputField:
            rawX = anchor.rect.minX
            desiredArrowTargetX = anchor.rect.minX + defaultArrowOffsetFromLeading
            if arrowEdge == .top {
                rawY = anchor.rect.minY - panelSize.height - panelSpacingFromAnchor
            } else {
                rawY = anchor.rect.maxY + panelSpacingFromAnchor
            }

        case .mouse:
            rawX = anchor.rect.origin.x + mouseOffsetX
            desiredArrowTargetX = nil
            let belowY = anchor.rect.origin.y - panelSize.height - mouseOffsetBelowY
            if belowY >= visible.minY + screenEdgePadding {
                rawY = belowY
            } else {
                rawY = anchor.rect.origin.y + mouseOffsetAboveY
            }

        case .fallback:
            let origin = NSPoint(
                x: visible.maxX - panelSize.width - fallbackCornerMargin,
                y: visible.maxY - panelSize.height - fallbackCornerMargin
            )
            return PanelPlacement(origin: origin, arrowOffsetFromLeading: defaultArrowOffsetFromLeading)
        }

        let clampedX = min(
            max(rawX, visible.minX + screenEdgePadding),
            visible.maxX - panelSize.width - screenEdgePadding
        )
        let clampedY = min(
            max(rawY, visible.minY + screenEdgePadding),
            visible.maxY - panelSize.height - screenEdgePadding
        )
        let arrowOffset = desiredArrowTargetX.map { $0 - clampedX } ?? defaultArrowOffsetFromLeading
        return PanelPlacement(
            origin: NSPoint(x: clampedX, y: clampedY),
            arrowOffsetFromLeading: arrowOffset
        )
    }

    nonisolated private static func runAXProbe(context: AccessibilityProbeContext) async -> AccessibilityProbeResult {
        let initial = await executeAXProbeOnQueue(context: context, allowLazyEnhance: true)
        guard initial.needsPostEnhanceRetry, !Task.isCancelled else {
            return initial
        }

        // Chromium/Electron build DOM accessibility trees asynchronously after AX activation.
        do {
            try await Task.sleep(nanoseconds: postEnhanceRetryDelayNanoseconds)
        } catch {
            return initial
        }
        guard !Task.isCancelled else { return initial }

        let retried = await executeAXProbeOnQueue(context: context, allowLazyEnhance: false)
        return AccessibilityProbeResult(
            snapshot: retried.snapshot,
            newlyEnhancedKey: initial.newlyEnhancedKey,
            needsPostEnhanceRetry: false
        )
    }

    nonisolated private static func executeAXProbeOnQueue(
        context: AccessibilityProbeContext,
        allowLazyEnhance: Bool
    ) async -> AccessibilityProbeResult {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                axProbeQueue.async {
                    let result = probeFocusedInput(
                        context: context,
                        allowLazyEnhance: allowLazyEnhance,
                        isCancelled: { cancelled.withLock { $0 } }
                    )
                    continuation.resume(returning: result)
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    nonisolated private static func probeFocusedInput(
        context: AccessibilityProbeContext,
        allowLazyEnhance: Bool,
        isCancelled: () -> Bool
    ) -> AccessibilityProbeResult {
        let empty = FocusedInputProbeSnapshot(targetPID: nil, isEligibleForAutoInput: false, floatingAnchor: nil)
        guard !isCancelled(), let frontmostApp = context.frontmostApp else {
            return AccessibilityProbeResult(snapshot: empty, newlyEnhancedKey: nil, needsPostEnhanceRetry: false)
        }

        var newlyEnhancedKey: EnhancedAXAppKey?

        var focused = focusedEditableElement(frontmostApp: frontmostApp)
        if allowLazyEnhance, focused == nil, !isCancelled() {
            let appKey = EnhancedAXAppKey(pid: frontmostApp.pid, launchDate: frontmostApp.launchDate)
            if !context.alreadyEnhancedKeys.contains(appKey) {
                switch enableEnhancedAccessibilityLazily(for: frontmostApp) {
                case .enabled:
                    newlyEnhancedKey = appKey
                    if !isCancelled() {
                        focused = focusedEditableElement(frontmostApp: frontmostApp)
                    }
                    if focused == nil {
                        return AccessibilityProbeResult(
                            snapshot: empty,
                            newlyEnhancedKey: newlyEnhancedKey,
                            needsPostEnhanceRetry: true
                        )
                    }
                case .unsupported:
                    newlyEnhancedKey = appKey
                case .failed:
                    break
                }
            }
        }

        guard !isCancelled(), let (element, role, pid) = focused, pid == frontmostApp.pid else {
            return AccessibilityProbeResult(snapshot: empty, newlyEnhancedKey: newlyEnhancedKey, needsPostEnhanceRetry: false)
        }

        let focusKey = FocusKey(pid: pid, elementHash: CFHash(element), role: role)
        let fieldRect = elementBoundsInAppKitCoordinates(for: element, primaryHeight: context.primaryScreenHeight)
        guard !isCancelled() else {
            return AccessibilityProbeResult(snapshot: empty, newlyEnhancedKey: newlyEnhancedKey, needsPostEnhanceRetry: false)
        }
        let fieldScreen = fieldRect.flatMap { screenIntersecting($0, screens: context.screens, useVisibleFrame: false) }

        let isEligibleForAutoInput: Bool
        if let fieldRect, let fieldScreen {
            isEligibleForAutoInput = isCompactContainer(
                fieldRect,
                in: fieldScreen.visibleFrame,
                maxWidthRatio: maxAutoInputWidthRatio
            )
        } else {
            isEligibleForAutoInput = false
        }

        guard !isCancelled() else {
            return AccessibilityProbeResult(snapshot: empty, newlyEnhancedKey: newlyEnhancedKey, needsPostEnhanceRetry: false)
        }

        // L1: Exact caret bounds validated against visible screen area and element bounds (when available).
        if let caretRect = caretRectInAppKitCoordinates(
            for: element,
            primaryHeight: context.primaryScreenHeight,
            rejectDegenerateZeroOrigin: fieldRect == nil
        ),
           let screen = screenIntersecting(caretRect, screens: context.screens, useVisibleFrame: true),
           isCaretConsistentWithField(caretRect, fieldRect: fieldRect) {
            let anchor = FloatingAnchor(
                kind: .caret,
                rect: caretRect,
                screenVisibleFrame: screen.visibleFrame,
                focusKey: focusKey
            )
            return AccessibilityProbeResult(
                snapshot: FocusedInputProbeSnapshot(
                    targetPID: pid,
                    isEligibleForAutoInput: isEligibleForAutoInput,
                    floatingAnchor: anchor
                ),
                newlyEnhancedKey: newlyEnhancedKey,
                needsPostEnhanceRetry: false
            )
        }

        // L2: Single-line / compact input field bounds (e.g. AXSecureTextField).
        if let fieldRect,
           let fieldScreen,
           isCompactContainer(fieldRect, in: fieldScreen.visibleFrame, maxWidthRatio: maxCompactInputWidthRatio) {
            let anchor = FloatingAnchor(
                kind: .inputField,
                rect: fieldRect,
                screenVisibleFrame: fieldScreen.visibleFrame,
                focusKey: focusKey
            )
            return AccessibilityProbeResult(
                snapshot: FocusedInputProbeSnapshot(
                    targetPID: pid,
                    isEligibleForAutoInput: isEligibleForAutoInput,
                    floatingAnchor: anchor
                ),
                newlyEnhancedKey: newlyEnhancedKey,
                needsPostEnhanceRetry: false
            )
        }

        return AccessibilityProbeResult(
            snapshot: FocusedInputProbeSnapshot(
                targetPID: pid,
                isEligibleForAutoInput: isEligibleForAutoInput,
                floatingAnchor: nil
            ),
            newlyEnhancedKey: newlyEnhancedKey,
            needsPostEnhanceRetry: false
        )
    }

    nonisolated private static func isCaretConsistentWithField(_ caretRect: CGRect, fieldRect: CGRect?) -> Bool {
        guard let fieldRect else { return true }
        let probeCaret = CGRect(
            x: caretRect.minX,
            y: caretRect.minY,
            width: max(caretRect.width, 1),
            height: max(caretRect.height, 1)
        )
        return fieldRect.insetBy(dx: -caretFieldTolerance, dy: -caretFieldTolerance).intersects(probeCaret)
    }

    nonisolated private static func isCompactContainer(
        _ rect: CGRect,
        in visibleFrame: CGRect,
        maxWidthRatio: CGFloat
    ) -> Bool {
        rect.height <= maxCompactInputHeight && rect.width <= visibleFrame.width * maxWidthRatio
    }

    nonisolated private static func enableEnhancedAccessibilityLazily(for app: AppSnapshot) -> EnhancedAXOutcome {
        guard let bundleID = app.bundleIdentifier else { return .failed }
        let isBrowser = chromiumBrowserBundleIDs.contains(bundleID)
        let isElectron = electronAppBundleIDs.contains(bundleID) || bundleID.lowercased().contains(".electron.")
        guard isBrowser || isElectron else { return .failed }

        let appElement = AXUIElementCreateApplication(app.pid)
        AXUIElementSetMessagingTimeout(appElement, axMessagingTimeout)

        if isElectron {
            let manualResult = AXUIElementSetAttributeValue(
                appElement,
                "AXManualAccessibility" as CFString,
                kCFBooleanTrue
            )
            if manualResult == .success {
                return .enabled
            }
        }

        let enhancedResult = AXUIElementSetAttributeValue(
            appElement,
            "AXEnhancedUserInterface" as CFString,
            kCFBooleanTrue
        )
        switch enhancedResult {
        case .success:
            return .enabled
        case .attributeUnsupported:
            return .unsupported
        default:
            return .failed
        }
    }

    nonisolated private static func focusedEditableElement(
        frontmostApp: AppSnapshot
    ) -> (element: AXUIElement, role: String, pid: pid_t)? {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, axMessagingTimeout)

        let candidate: AXUIElement?
        if let systemFocused = copyFocusedElement(from: systemWide) {
            var systemPID: pid_t = 0
            AXUIElementGetPid(systemFocused, &systemPID)
            // Do not fall back to frontmostApp when a non-activating overlay (e.g. password manager) owns system focus.
            guard systemPID == frontmostApp.pid else { return nil }
            candidate = systemFocused
        } else {
            let appElement = AXUIElementCreateApplication(frontmostApp.pid)
            AXUIElementSetMessagingTimeout(appElement, axMessagingTimeout)
            candidate = copyFocusedElement(from: appElement)
        }

        guard let element = candidate else { return nil }
        AXUIElementSetMessagingTimeout(element, axMessagingTimeout)

        var elementPID: pid_t = 0
        AXUIElementGetPid(element, &elementPID)
        guard elementPID == frontmostApp.pid else { return nil }

        let role = copyStringAttribute(element, attribute: kAXRoleAttribute as CFString) ?? ""
        guard isEditableElement(element, role: role) else { return nil }

        return (element, role, elementPID)
    }

    nonisolated private static func copyFocusedElement(from container: AXUIElement) -> AXUIElement? {
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            container,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        ) == .success,
        let focusedRef,
        CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(focusedRef, to: AXUIElement.self)
    }

    nonisolated private static func isEditableElement(_ element: AXUIElement, role: String) -> Bool {
        if nonEditableRoles.contains(role) {
            return false
        }
        if copyBoolAttribute(element, attribute: kAXEnabledAttribute as CFString) == false {
            return false
        }

        let editableFlag = copyBoolAttribute(element, attribute: "AXEditable" as CFString)
        if editableFlag == false {
            return false
        }

        if supportedInputRoles.contains(role) {
            let subrole = copyStringAttribute(element, attribute: kAXSubroleAttribute as CFString)
            // Secure text fields expose AXSecureTextField as AXSubrole on macOS and may withhold settability checks.
            if role == "AXSecureTextField" || subrole == (kAXSecureTextFieldSubrole as String) {
                return true
            }
            if editableFlag == true {
                return true
            }
            return isAttributeSettable(element, attribute: kAXValueAttribute as CFString)
                || isAttributeSettable(element, attribute: kAXSelectedTextAttribute as CFString)
        }

        // For Web/Electron contenteditable containers (AXWebArea / AXGroup / AXGenericElement), require explicit AXEditable.
        return editableFlag == true
    }

    nonisolated private static func isAttributeSettable(_ element: AXUIElement, attribute: CFString) -> Bool {
        var isSettable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(element, attribute, &isSettable) == .success else {
            return false
        }
        return isSettable.boolValue
    }

    nonisolated private static func caretRectInAppKitCoordinates(
        for element: AXUIElement,
        primaryHeight: CGFloat?,
        rejectDegenerateZeroOrigin: Bool
    ) -> CGRect? {
        if let rect = caretRectFromSelectedTextRange(
            for: element,
            primaryHeight: primaryHeight,
            rejectDegenerateZeroOrigin: rejectDegenerateZeroOrigin
        ) {
            return rect
        }
        if let rect = caretRectFromTextMarkerRange(
            for: element,
            primaryHeight: primaryHeight,
            rejectDegenerateZeroOrigin: rejectDegenerateZeroOrigin
        ) {
            return rect
        }
        return nil
    }

    nonisolated private static func caretRectFromSelectedTextRange(
        for element: AXUIElement,
        primaryHeight: CGFloat?,
        rejectDegenerateZeroOrigin: Bool
    ) -> CGRect? {
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &rangeRef
        ) == .success,
        let rangeRef,
        CFGetTypeID(rangeRef) == AXValueGetTypeID() else {
            return nil
        }

        let rangeValue = unsafeDowncast(rangeRef, to: AXValue.self)
        var selectedRange = CFRange(location: 0, length: 0)
        guard AXValueGetValue(rangeValue, .cfRange, &selectedRange), selectedRange.location >= 0 else {
            return nil
        }

        var zeroLengthRange = CFRange(location: selectedRange.location, length: 0)
        if let rect = boundsForCFRange(
            element,
            range: &zeroLengthRange,
            primaryHeight: primaryHeight,
            rejectDegenerateZeroOrigin: rejectDegenerateZeroOrigin
        ) {
            return rect
        }

        // When a non-empty selection is active (including location == 0), probe the leading character.
        if selectedRange.length > 0 {
            var leadingCharRange = CFRange(location: selectedRange.location, length: 1)
            if let rect = boundsForCFRange(
                element,
                range: &leadingCharRange,
                primaryHeight: primaryHeight,
                rejectDegenerateZeroOrigin: rejectDegenerateZeroOrigin
            ),
               rect.width <= 40 {
                return CGRect(x: rect.minX, y: rect.minY, width: 1, height: rect.height)
            }
        }

        if selectedRange.location > 0 {
            var previousCharRange = CFRange(location: selectedRange.location - 1, length: 1)
            let prevText = stringForCFRange(element, range: &previousCharRange)
            if prevText != "\n" && prevText != "\r",
               let rect = boundsForCFRange(
                element,
                range: &previousCharRange,
                primaryHeight: primaryHeight,
                rejectDegenerateZeroOrigin: rejectDegenerateZeroOrigin
               ),
               rect.width <= 40 {
                return CGRect(x: rect.maxX, y: rect.minY, width: 1, height: rect.height)
            }
        }

        return nil
    }

    nonisolated private static func stringForCFRange(_ element: AXUIElement, range: inout CFRange) -> String? {
        guard let param = AXValueCreate(.cfRange, &range) else { return nil }
        var textRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXStringForRangeParameterizedAttribute as CFString,
            param,
            &textRef
        ) == .success,
        let text = textRef as? String else {
            return nil
        }
        return text
    }

    nonisolated private static func boundsForCFRange(
        _ element: AXUIElement,
        range: inout CFRange,
        primaryHeight: CGFloat?,
        rejectDegenerateZeroOrigin: Bool
    ) -> CGRect? {
        guard let param = AXValueCreate(.cfRange, &range) else { return nil }
        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            param,
            &boundsRef
        ) == .success,
        let boundsRef,
        CFGetTypeID(boundsRef) == AXValueGetTypeID() else {
            return nil
        }

        var axRect = CGRect.zero
        let boundsValue = unsafeDowncast(boundsRef, to: AXValue.self)
        guard AXValueGetValue(boundsValue, .cgRect, &axRect) else { return nil }
        return validatedCaretRect(
            fromAXRect: axRect,
            primaryHeight: primaryHeight,
            rejectDegenerateZeroOrigin: rejectDegenerateZeroOrigin
        )
    }

    nonisolated private static func caretRectFromTextMarkerRange(
        for element: AXUIElement,
        primaryHeight: CGFloat?,
        rejectDegenerateZeroOrigin: Bool
    ) -> CGRect? {
        var markerRangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            "AXSelectedTextMarkerRange" as CFString,
            &markerRangeRef
        ) == .success,
        let markerRangeRef else {
            return nil
        }

        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            "AXBoundsForTextMarkerRange" as CFString,
            markerRangeRef,
            &boundsRef
        ) == .success,
        let boundsRef,
        CFGetTypeID(boundsRef) == AXValueGetTypeID() else {
            return nil
        }

        var axRect = CGRect.zero
        let boundsValue = unsafeDowncast(boundsRef, to: AXValue.self)
        guard AXValueGetValue(boundsValue, .cgRect, &axRect) else { return nil }
        return validatedCaretRect(
            fromAXRect: axRect,
            primaryHeight: primaryHeight,
            rejectDegenerateZeroOrigin: rejectDegenerateZeroOrigin
        )
    }

    nonisolated private static func validatedCaretRect(
        fromAXRect axRect: CGRect,
        primaryHeight: CGFloat?,
        rejectDegenerateZeroOrigin: Bool
    ) -> CGRect? {
        guard isFiniteRect(axRect), axRect != .zero else { return nil }
        guard axRect.width >= 0, axRect.height >= 4, axRect.height <= 120 else { return nil }
        if rejectDegenerateZeroOrigin && axRect.origin == .zero && axRect.width <= 1 {
            return nil
        }
        return convertAXRectToAppKit(axRect, primaryHeight: primaryHeight)
    }

    nonisolated private static func elementBoundsInAppKitCoordinates(
        for element: AXUIElement,
        primaryHeight: CGFloat?
    ) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }

        var origin = CGPoint.zero
        var size = CGSize.zero
        let posValue = unsafeDowncast(posRef, to: AXValue.self)
        let sizeValue = unsafeDowncast(sizeRef, to: AXValue.self)
        guard AXValueGetValue(posValue, .cgPoint, &origin),
              AXValueGetValue(sizeValue, .cgSize, &size) else {
            return nil
        }

        let axRect = CGRect(origin: origin, size: size)
        guard isFiniteRect(axRect), size.width > 0, size.height > 0 else { return nil }
        return convertAXRectToAppKit(axRect, primaryHeight: primaryHeight)
    }

    nonisolated private static func convertAXRectToAppKit(
        _ axRect: CGRect,
        primaryHeight: CGFloat?
    ) -> CGRect? {
        guard let primaryHeight else { return nil }
        let appKitY = primaryHeight - axRect.origin.y - axRect.size.height
        let converted = CGRect(x: axRect.origin.x, y: appKitY, width: axRect.size.width, height: axRect.size.height)
        return isFiniteRect(converted) ? converted : nil
    }

    nonisolated private static func screenIntersecting(
        _ rect: CGRect,
        screens: [ScreenSnapshot],
        useVisibleFrame: Bool
    ) -> ScreenSnapshot? {
        let probeRect = CGRect(
            x: rect.minX,
            y: rect.minY,
            width: max(rect.width, 1),
            height: max(rect.height, 1)
        )
        var bestScreen: ScreenSnapshot?
        var bestArea: CGFloat = 0
        for screen in screens {
            let bounds = useVisibleFrame ? screen.visibleFrame : screen.frame
            let intersection = bounds.intersection(probeRect)
            if intersection.isNull || intersection.isEmpty {
                continue
            }
            let area = intersection.width * intersection.height
            if area > bestArea {
                bestArea = area
                bestScreen = screen
            }
        }
        return bestScreen
    }

    nonisolated private static func isFiniteRect(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite
            && rect.origin.y.isFinite
            && rect.size.width.isFinite
            && rect.size.height.isFinite
    }

    nonisolated private static func copyStringAttribute(_ element: AXUIElement, attribute: CFString) -> String? {
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &valueRef) == .success,
              let value = valueRef as? String else {
            return nil
        }
        return value
    }

    nonisolated private static func copyBoolAttribute(_ element: AXUIElement, attribute: CFString) -> Bool? {
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &valueRef) == .success,
              let valueRef,
              CFGetTypeID(valueRef) == CFBooleanGetTypeID() else {
            return nil
        }
        return CFBooleanGetValue(unsafeDowncast(valueRef, to: CFBoolean.self))
    }
}
