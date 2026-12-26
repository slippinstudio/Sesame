import AppKit
import CoreGraphics
import Foundation

@MainActor
final class ClipboardAndInputService {
    private struct PasteboardSnapshot {
        let items: [[(NSPasteboard.PasteboardType, Data)]]
    }

    func isFrontmostAppIgnored(ignoredBundleIDs: [String]) -> Bool {
        let normalized = ignoredBundleIDs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard !normalized.isEmpty else { return false }
        guard let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() else {
            return false
        }
        return normalized.contains(frontmost)
    }

    func copy(_ text: String, restoreAfter delay: TimeInterval? = nil) {
        let pasteboard = NSPasteboard.general
        let snapshot = delay != nil ? captureSnapshot(from: pasteboard) : nil

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        if let delay, let snapshot {
            let changeCountAfterCopy = pasteboard.changeCount
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard pasteboard.changeCount == changeCountAfterCopy else { return }
                self.restoreSnapshot(snapshot, to: pasteboard)
            }
        }
    }

    func pasteCommandV() {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        let vKeyCode: CGKeyCode = 9 // 'v' on ANSI layout
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    func typeTextDirectly(_ text: String) async {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        // Post one event pair per UTF-16 unit with a brief spacing so multi-box OTP fields
        // and Electron apps can advance focus between characters without dropping digits.
        for unit in text.utf16 {
            var codeUnit = unit
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                continue
            }
            keyDown.flags = []
            keyUp.flags = []
            keyDown.keyboardSetUnicodeString(stringLength: 1, unicodeString: &codeUnit)
            keyUp.keyboardSetUnicodeString(stringLength: 1, unicodeString: &codeUnit)
            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    func pressReturn() {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        let returnKeyCode: CGKeyCode = 36
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: returnKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: returnKeyCode, keyDown: false) else {
            return
        }
        keyDown.flags = []
        keyUp.flags = []
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    private func captureSnapshot(from pasteboard: NSPasteboard) -> PasteboardSnapshot {
        let items: [[(NSPasteboard.PasteboardType, Data)]] = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in
                guard let data = item.data(forType: type) else { return nil }
                return (type, data)
            }
        }
        return PasteboardSnapshot(items: items)
    }

    private func restoreSnapshot(_ snapshot: PasteboardSnapshot, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !snapshot.items.isEmpty else { return }
        let restoredItems: [NSPasteboardItem] = snapshot.items.map { entries in
            let item = NSPasteboardItem()
            for (type, data) in entries {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(restoredItems)
    }
}
