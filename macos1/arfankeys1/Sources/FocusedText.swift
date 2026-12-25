import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Reads the text before the cursor from whatever field has the keyboard, through
/// the Accessibility API. That is the real sentence, including what was there
/// before this app started watching and what was pasted or corrected since.
enum FocusedText {
    /// Metadata-only check before persisting a completed word; unknown focus is not learned.
    static func allowsLearning() -> Bool {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(), NSWorkspace.shared.frontmostApplication?.processIdentifier != getpid() else { return false }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        guard let focused = value(of: system, kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        let element = focused as! AXUIElement
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner != getpid() else { return false }
        return value(of: element, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole as String
    }
    /// Nil when there is nothing to read: no text field, a password field, this app's
    /// own windows, an app that does not answer, or no Accessibility access.
    static func beforeCursor() -> String? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return nil }
        let system = AXUIElementCreateSystemWide()
        // The call blocks until the other app answers. A stuck app must not hold the keyboard up.
        AXUIElementSetMessagingTimeout(system, 0.25)
        guard let focused = value(of: system, kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        var owner: pid_t = 0
        // Never this app's own fields: one of them holds an API key.
        guard AXUIElementGetPid(element, &owner) == .success, owner != getpid() else { return nil }
        if value(of: element, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole as String { return nil }
        guard let selection = value(of: element, kAXSelectedTextRangeAttribute), CFGetTypeID(selection) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(selection as! AXValue, .cfRange, &range), range.location >= 0 else { return nil }
        // Twice the context limit, in UTF-16 units, is plenty and keeps a long document from being copied whole.
        let start = max(0, range.location - WordTracker.contextLimit * 2)
        var wanted = CFRange(location: start, length: range.location - start)
        if wanted.length == 0 { return "" }
        if let parameter = AXValueCreate(.cfRange, &wanted) {
            var result: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &result) == .success,
               let text = result as? String { return text }
        }
        // Not every app answers for a range; all of them that expose text have the whole value.
        guard let whole = value(of: element, kAXValueAttribute) as? NSString, range.location <= whole.length else { return nil }
        return whole.substring(with: NSRange(location: start, length: range.location - start))
    }

    /// Chromium and Electron apps build their accessibility tree only when asked. This asks.
    static func wake(_ app: NSRunningApplication?) {
        guard let app, app.processIdentifier != getpid(), AXIsProcessTrusted() else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
        AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    private static func value(of element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }
}
