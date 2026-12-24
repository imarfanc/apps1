import ApplicationServices

extension AXUIElement {
    /// One Accessibility attribute of this element, or nil when the element
    /// does not answer or has none. The one place the app reads an attribute.
    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }
    /// A text attribute, such as a title or a role.
    func string(_ name: String) -> String? { attribute(name) as? String }
}
