import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

@MainActor
final class ClipboardAndInputService {
    private struct PasteboardSnapshot {
        let items: [[(NSPasteboard.PasteboardType, Data)]]
    }

    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let maxSnapshotItemBytes = 5 * 1024 * 1024 // 5 MB

    private var pendingRestoreSnapshot: PasteboardSnapshot?
    private var pendingRestoreTask: Task<Void, Never>?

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
        if delay != nil, pendingRestoreSnapshot == nil {
            pendingRestoreSnapshot = captureSnapshot(from: pasteboard)
        }

        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Mark as transient & concealed so clipboard history managers do not store OTP codes.
        item.setData(Data(), forType: Self.transientType)
        item.setData(Data(), forType: Self.concealedType)

        pasteboard.clearContents()
        pasteboard.writeObjects([item])

        pendingRestoreTask?.cancel()
        pendingRestoreTask = nil

        if let delay, let snapshot = pendingRestoreSnapshot {
            let changeCountAfterCopy = pasteboard.changeCount
            pendingRestoreTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                defer {
                    self.pendingRestoreSnapshot = nil
                    self.pendingRestoreTask = nil
                }
                guard pasteboard.changeCount == changeCountAfterCopy else { return }
                self.restoreSnapshot(snapshot, to: pasteboard)
            }
        }
    }

    func pasteCommandV() {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        let vKeyCode = Self.virtualKeyCode(for: "v") ?? CGKeyCode(kVK_ANSI_V)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cgSessionEventTap)
        keyUp.post(tap: .cgSessionEventTap)
    }

    func typeTextDirectly(_ text: String) async {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        // Post one event pair per UTF-16 unit with a brief spacing so multi-box OTP fields
        // and Electron apps can advance focus between characters without dropping digits.
        for unit in text.utf16 {
            var codeUnit = unit
            let virtualKey: CGKeyCode
            if let scalar = UnicodeScalar(unit), scalar.isASCII {
                virtualKey = Self.asciiVirtualKeyCode(for: Character(scalar)) ?? 0
            } else {
                virtualKey = 0
            }
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: false) else {
                continue
            }
            keyDown.flags = []
            keyUp.flags = []
            keyDown.keyboardSetUnicodeString(stringLength: 1, unicodeString: &codeUnit)
            keyUp.keyboardSetUnicodeString(stringLength: 1, unicodeString: &codeUnit)
            keyDown.post(tap: .cgSessionEventTap)
            keyUp.post(tap: .cgSessionEventTap)
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    func pressReturn() {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        let returnKeyCode = CGKeyCode(kVK_Return)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: returnKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: returnKeyCode, keyDown: false) else {
            return
        }
        keyDown.flags = []
        keyUp.flags = []
        keyDown.post(tap: .cgSessionEventTap)
        keyUp.post(tap: .cgSessionEventTap)
    }

    private func captureSnapshot(from pasteboard: NSPasteboard) -> PasteboardSnapshot {
        let items: [[(NSPasteboard.PasteboardType, Data)]] = (pasteboard.pasteboardItems ?? []).compactMap { item in
            let entries: [(NSPasteboard.PasteboardType, Data)] = item.types.compactMap { type in
                let raw = type.rawValue.lowercased()
                if raw.contains("promise") || type == Self.transientType || type == Self.concealedType {
                    return nil
                }
                guard let data = item.data(forType: type), data.count <= Self.maxSnapshotItemBytes else {
                    return nil
                }
                return (type, data)
            }
            return entries.isEmpty ? nil : entries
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

    private static func virtualKeyCode(for target: Character) -> CGKeyCode? {
        guard let inputSource = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawLayout = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let layoutData = unsafeBitCast(rawLayout, to: CFData.self) as Data
        let targetLower = String(target).lowercased()

        return layoutData.withUnsafeBytes { rawBuffer -> CGKeyCode? in
            guard let layoutPtr = rawBuffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return nil
            }
            let keyboardType = UInt32(LMGetKbdType())
            for keyCode in 0..<128 {
                var deadKeyState: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layoutPtr,
                    UInt16(keyCode),
                    UInt16(kUCKeyActionDisplay),
                    0,
                    keyboardType,
                    OptionBits(kUCKeyTranslateNoDeadKeysBit),
                    &deadKeyState,
                    chars.count,
                    &length,
                    &chars
                )
                if status == noErr && length > 0 {
                    let translated = String(utf16CodeUnits: chars, count: length).lowercased()
                    if translated == targetLower {
                        return CGKeyCode(keyCode)
                    }
                }
            }
            return nil
        }
    }

    private static func asciiVirtualKeyCode(for char: Character) -> CGKeyCode? {
        switch char.lowercased() {
        case "0": return CGKeyCode(kVK_ANSI_0)
        case "1": return CGKeyCode(kVK_ANSI_1)
        case "2": return CGKeyCode(kVK_ANSI_2)
        case "3": return CGKeyCode(kVK_ANSI_3)
        case "4": return CGKeyCode(kVK_ANSI_4)
        case "5": return CGKeyCode(kVK_ANSI_5)
        case "6": return CGKeyCode(kVK_ANSI_6)
        case "7": return CGKeyCode(kVK_ANSI_7)
        case "8": return CGKeyCode(kVK_ANSI_8)
        case "9": return CGKeyCode(kVK_ANSI_9)
        case "-": return CGKeyCode(kVK_ANSI_Minus)
        case "a": return CGKeyCode(kVK_ANSI_A)
        case "b": return CGKeyCode(kVK_ANSI_B)
        case "c": return CGKeyCode(kVK_ANSI_C)
        case "d": return CGKeyCode(kVK_ANSI_D)
        case "e": return CGKeyCode(kVK_ANSI_E)
        case "f": return CGKeyCode(kVK_ANSI_F)
        case "g": return CGKeyCode(kVK_ANSI_G)
        case "h": return CGKeyCode(kVK_ANSI_H)
        case "i": return CGKeyCode(kVK_ANSI_I)
        case "j": return CGKeyCode(kVK_ANSI_J)
        case "k": return CGKeyCode(kVK_ANSI_K)
        case "l": return CGKeyCode(kVK_ANSI_L)
        case "m": return CGKeyCode(kVK_ANSI_M)
        case "n": return CGKeyCode(kVK_ANSI_N)
        case "o": return CGKeyCode(kVK_ANSI_O)
        case "p": return CGKeyCode(kVK_ANSI_P)
        case "q": return CGKeyCode(kVK_ANSI_Q)
        case "r": return CGKeyCode(kVK_ANSI_R)
        case "s": return CGKeyCode(kVK_ANSI_S)
        case "t": return CGKeyCode(kVK_ANSI_T)
        case "u": return CGKeyCode(kVK_ANSI_U)
        case "v": return CGKeyCode(kVK_ANSI_V)
        case "w": return CGKeyCode(kVK_ANSI_W)
        case "x": return CGKeyCode(kVK_ANSI_X)
        case "y": return CGKeyCode(kVK_ANSI_Y)
        case "z": return CGKeyCode(kVK_ANSI_Z)
        default: return nil
        }
    }
}
