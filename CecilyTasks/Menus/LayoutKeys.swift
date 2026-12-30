import Carbon.HIToolbox
import Foundation

/// The keys of the keyboard layout in use, for shortcuts registered by key code: the key that types
/// a letter is in a different place in Dvorak, AZERTY and other layouts than in QWERTY.
enum LayoutKeys {
    /// The key code of the key that types `letter` on its own in the keyboard layout in use, or
    /// in the ASCII-capable layout an input method types with; nil when neither has one.
    static func code(typing letter: Character) -> Int? {
        let sources = [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()]
        for source in sources.compactMap({ $0?.takeRetainedValue() }) {
            if let code = code(typing: letter, in: source) { return code }
        }
        return nil
    }

    private static func code(typing letter: Character, in source: TISInputSource) -> Int? {
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        let wanted = String(letter).lowercased()
        return data.withUnsafeBytes { bytes -> Int? in
            guard let layout = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            for code in 0..<128 {
                var deadKeys: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                    &deadKeys, characters.count, &length, &characters)
                if status == noErr, length > 0, String(utf16CodeUnits: characters, count: length).lowercased() == wanted { return code }
            }
            return nil
        }
    }

    /// Calls `changed` on the main actor each time another keyboard layout or input source is
    /// chosen, until the returned observer is released.
    static func observeChanges(_ changed: @escaping @MainActor () -> Void) -> NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { changed() }
        }
    }
}
