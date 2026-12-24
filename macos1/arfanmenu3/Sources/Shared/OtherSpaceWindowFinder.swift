import AppKit
import ApplicationServices

/// Finds an app's windows that live in another Space, such as a full-screen
/// window, which sits in a Space of its own.
///
/// Accessibility's window list (`kAXWindowsAttribute`) only holds the windows
/// of the Space on screen, so those windows are missing from it. The window
/// server still lists them, so they are found by asking the app for its
/// Accessibility elements one id at a time through a remote token, and
/// matching each window element to the window server's id. Both functions are
/// private symbols in the public ApplicationServices framework, loaded with
/// `dlsym`; when macOS drops them this finds nothing and cycling stays as it was.
@MainActor
enum OtherSpaceWindowFinder {
    private typealias CreateWithToken = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private typealias GetWindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    private static let symbols: (create: CreateWithToken, windowID: GetWindowID)? = {
        guard let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_NOW),
              let create = dlsym(handle, "_AXUIElementCreateWithRemoteToken"),
              let windowID = dlsym(handle, "_AXUIElementGetWindow") else { return nil }
        return (unsafeBitCast(create, to: CreateWithToken.self), unsafeBitCast(windowID, to: GetWindowID.self))
    }()

    /// Element ids to try, and how long one search may take.
    static let idLimit: UInt64 = 100_000
    static let timeBudget: TimeInterval = 0.5
    /// Smaller off-screen windows are toolbars, tooltips and other helpers.
    static let minimumSide: CGFloat = 200

    private static var found: [Int32: [CGWindowID: AXUIElement]] = [:]
    private static var unfindable: [Int32: Set<CGWindowID>] = [:]

    static func windowID(_ element: AXUIElement) -> CGWindowID? {
        guard let symbols else { return nil }
        var id: CGWindowID = 0
        return symbols.windowID(element, &id) == .success && id != 0 ? id : nil
    }

    /// The app's windows that are off screen and not in `listed`. A window
    /// that a search could not match is not searched for again while it exists.
    static func windows(pid: Int32, listed: [AXUIElement]) -> [AXUIElement] {
        guard let symbols, AXIsProcessTrusted() else { return [] }
        let listedIDs = Set(listed.compactMap(windowID))
        let candidates = offScreenWindowIDs(pid: pid).subtracting(listedIDs)
        let running = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        found = found.filter { running.contains($0.key) }
        unfindable = unfindable.filter { running.contains($0.key) }
        var known = (found[pid] ?? [:]).filter { candidates.contains($0.key) }
        var missing = candidates.subtracting(known.keys).subtracting(unfindable[pid] ?? [])
        if !missing.isEmpty {
            let deadline = Date().addingTimeInterval(timeBudget)
            for id in 0..<idLimit {
                if id % 1000 == 0, Date() > deadline { break }
                guard let element = symbols.create(token(pid: pid, id: id))?.takeRetainedValue() else { continue }
                AXUIElementSetMessagingTimeout(element, 0.05)
                guard element.string(kAXRoleAttribute) == kAXWindowRole,
                      let windowID = windowID(element), missing.contains(windowID) else { continue }
                known[windowID] = element
                missing.remove(windowID)
                if missing.isEmpty { break }
            }
            unfindable[pid, default: []].formUnion(missing)
        }
        unfindable[pid] = unfindable[pid]?.intersection(candidates)
        found[pid] = known
        return Array(known.values)
    }

    static func isFullScreen(_ window: AXUIElement) -> Bool {
        (window.attribute("AXFullScreen") as? Bool) == true
    }

    private static func offScreenWindowIDs(pid: Int32) -> Set<CGWindowID> {
        guard let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        var ids = Set<CGWindowID>()
        for info in all where (info[kCGWindowOwnerPID as String] as? Int32) == pid
            && (info[kCGWindowLayer as String] as? Int) == 0
            && (info[kCGWindowIsOnscreen as String] as? Bool) != true {
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width >= minimumSide, rect.height >= minimumSide else { continue }
            ids.insert(id)
        }
        return ids
    }

    /// The remote token layout: process id, zero, the 'coco' marker, element id.
    static func token(pid: Int32, id: UInt64) -> CFData {
        var data = Data(count: 20)
        data.withUnsafeMutableBytes { bytes in
            bytes.storeBytes(of: pid, toByteOffset: 0, as: Int32.self)
            bytes.storeBytes(of: Int32(0), toByteOffset: 4, as: Int32.self)
            bytes.storeBytes(of: Int32(0x636f_636f), toByteOffset: 8, as: Int32.self)
            bytes.storeBytes(of: id, toByteOffset: 12, as: UInt64.self)
        }
        return data as CFData
    }
}
