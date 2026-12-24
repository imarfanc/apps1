import Foundation
import IOKit.hid
import IOKit.hidsystem

/// Installs only ArfanMenu3's Caps Lock mapping and restores the mapping that was
/// present beforehand. Other key mappings remain untouched.
final class CapsLockRemapper {
    private static let propertyKey = "UserKeyMapping" as CFString
    private let sourceKey = "HIDKeyboardModifierMappingSrc"
    private let destinationKey = "HIDKeyboardModifierMappingDst"
    private let capsLockUsage: UInt64 = 0x700000039
    private let f18Usage: UInt64 = 0x70000006D
    private var originalCapsMappings: [[String: NSNumber]]?
    private let readMappings: () -> [[String: NSNumber]]?
    private let writeMappings: ([[String: NSNumber]]) -> Bool
    private(set) var diagnostic: String?

    init(readMappings: @escaping () -> [[String: NSNumber]]? = CapsLockRemapper.readSystemMappings,
         writeMappings: @escaping ([[String: NSNumber]]) -> Bool = CapsLockRemapper.writeSystemMappings) {
        self.readMappings = readMappings
        self.writeMappings = writeMappings
    }

    var isInstalled: Bool {
        currentMappings?.contains(where: isArfanMenu3Mapping) == true
    }

    func install() -> Bool {
        guard let current = currentMappings else {
            diagnostic = "Existing macOS key mappings could not be read safely."
            return false
        }
        if originalCapsMappings == nil {
            let existingCapsMappings = current.filter(isCapsLockMapping)
            // An exact F18 mapping can be left behind only by an abnormal exit.
            // Adopt it so turning SuperKey off removes it instead of preserving it.
            originalCapsMappings = existingCapsMappings.allSatisfy(isArfanMenu3Mapping) ? [] : existingCapsMappings
        }
        var updated = current.filter { !isCapsLockMapping($0) }
        updated.append([sourceKey: NSNumber(value: capsLockUsage), destinationKey: NSNumber(value: f18Usage)])
        guard writeMappings(updated), isInstalled else {
            diagnostic = "macOS rejected the temporary Caps Lock mapping."
            return false
        }
        diagnostic = nil
        return true
    }

    func restore() {
        guard let originalCapsMappings, let current = currentMappings else { return }
        var restored = current.filter { !isArfanMenu3Mapping($0) }
        // Another remapper may have changed Caps Lock while we were running.
        // Its new mapping wins; only remove the mapping we installed.
        if !restored.contains(where: isCapsLockMapping) { restored += originalCapsMappings }
        guard writeMappings(restored) else { return }
        self.originalCapsMappings = nil
    }

    func removeArfanMenu3Mapping() {
        guard let current = currentMappings else { return }
        let cleaned = current.filter { !isArfanMenu3Mapping($0) }
        if cleaned.count != current.count, !writeMappings(cleaned) { return }
        originalCapsMappings = nil
    }

    private var currentMappings: [[String: NSNumber]]? { readMappings() }

    private static func readSystemMappings() -> [[String: NSNumber]]? {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        let value = IOHIDEventSystemClientCopyProperty(client, propertyKey)
        guard let value else { return [] }
        return value as? [[String: NSNumber]]
    }

    private static func writeSystemMappings(_ mappings: [[String: NSNumber]]) -> Bool {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        return IOHIDEventSystemClientSetProperty(client, propertyKey, mappings as CFArray)
    }

    /// Remapped Caps Lock no longer reaches the HID lock handler. Set the
    /// actual lock (including the keyboard LED), not just synthetic flags.
    static func setCapsLockEnabled(_ enabled: Bool) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connection) == KERN_SUCCESS else { return false }
        defer { IOServiceClose(connection) }
        return IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), enabled) == KERN_SUCCESS
    }

    private func isCapsLockMapping(_ mapping: [String: NSNumber]) -> Bool {
        mapping[sourceKey]?.uint64Value == capsLockUsage
    }

    private func isArfanMenu3Mapping(_ mapping: [String: NSNumber]) -> Bool {
        isCapsLockMapping(mapping) && mapping[destinationKey]?.uint64Value == f18Usage
    }
}
