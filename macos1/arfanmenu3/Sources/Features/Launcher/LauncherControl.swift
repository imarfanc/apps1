import Foundation
import CryptoKit

/// Value operations shared by the native UI and the batch planner.
enum LauncherPins {
    static func pin(_ id: String, name: String?, in pins: inout [LauncherSavedApp]) throws {
        guard !pins.contains(where: { $0.id == id }) else { return }
        guard let name else { throw ControlError("unknownApp", "That app is no longer installed.") }
        guard pins.count < LauncherSavedApp.maximumCount else {
            throw ControlError("limit", "Remove an app from the list before adding another.")
        }
        pins.append(LauncherSavedApp(id: id, name: name))
    }

    static func assign(_ id: String, to categoryID: String?, categories: [LauncherCategory],
                       in pins: inout [LauncherSavedApp]) throws {
        guard categoryID == nil || categories.contains(where: { $0.id == categoryID }) else {
            throw ControlError("unknownCategory", "That category no longer exists.")
        }
        guard let index = pins.firstIndex(where: { $0.id == id }) else {
            throw ControlError("notPinned", "That app is no longer pinned.")
        }
        pins[index].categoryID = categoryID
    }
}

private struct LauncherPlan: Decodable {
    struct Pin: Decodable {
        let id: String
        let categoryID: String?
        let assignsCategory: Bool

        enum CodingKeys: CodingKey { case id, categoryID }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(String.self, forKey: .id)
            assignsCategory = values.contains(.categoryID)
            categoryID = try values.decodeIfPresent(String.self, forKey: .categoryID)
        }
    }
    let version: Int
    let expectedRevision: String
    let pins: [Pin]

    static func parse(_ data: Data) throws -> Self {
        // Reject misspelled fields before optional decoding can silently ignore them.
        guard data.count <= LauncherSocket.maximumPlan,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys) == ["version", "expectedRevision", "pins"],
              let rows = object["pins"] as? [[String: Any]],
              rows.allSatisfy({ Set($0.keys) == ["id", "categoryID"] || Set($0.keys) == ["id"] }) else {
            throw ControlError("invalidPlan", "Expected version, expectedRevision and pins with id and optional categoryID.")
        }
        let plan = try JSONDecoder().decode(Self.self, from: data)
        guard plan.version == 1, !plan.pins.isEmpty, plan.pins.count <= LauncherSavedApp.maximumCount else {
            throw ControlError("invalidPlan", "Use version 1 and 1–200 pins.")
        }
        return plan
    }
}

private struct LauncherState: Encodable {
    struct App: Encodable {
        let id: String
        let name: String
    }
    let scanned: Bool
    let apps: [App]
    let categories: [LauncherCategory]
    let hidden: [LauncherSavedApp]
    var pins: [LauncherSavedApp]

    func revision() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return SHA256.hash(data: try encoder.encode(self)).map { String(format: "%02x", $0) }.joined()
    }
}

private struct LauncherInspection: Encodable {
    let version = 1
    let revision: String
    let launcher: LauncherState
}

private struct LauncherResult: Encodable {
    struct Change: Encodable {
        let before: LauncherSavedApp?
        let after: LauncherSavedApp
    }
    let version = 1
    let dryRun: Bool
    let revision: String
    let plannedRevision: String
    let changes: [Change]
}

extension AppModel {
    /// No suspension between reading the revision and publishing a single validated array.
    func launcherControl(_ request: LauncherRequest) throws -> Data {
        try request.validate()
        switch request.command {
        case .inspect, .preview, .apply: break
        case .pin, .unpin, .hide, .unhide, .move, .assign, .unassign, .sort:
            try manageLauncher(request.command, request.arguments ?? [])
        default: return try featureControl(request.command, request.arguments ?? [])
        }
        var state = LauncherState(scanned: launcherIndex.hasScanned,
                                  apps: launcherIndex.apps.map { .init(id: $0.id, name: $0.name) },
                                  categories: settings.launcherCategories, hidden: settings.launcherHidden,
                                  pins: settings.launcherPins)
        let revision = try state.revision()
        if request.command != .preview && request.command != .apply {
            return try JSONEncoder().encode(LauncherInspection(revision: revision, launcher: state))
        }
        guard let data = request.plan else { throw ControlError("invalidPlan", "Missing plan.") }
        let plan = try LauncherPlan.parse(data)
        guard state.scanned else { throw ControlError("notReady", "Wait for the launcher scan and inspect again.") }
        guard revision == plan.expectedRevision else { throw ControlError("stale", "Launcher changed. Inspect and replan.") }
        guard LauncherCategory.isValid(state.categories), state.pins.count <= LauncherSavedApp.maximumCount,
              Set(state.pins.map(\.id)).count == state.pins.count else {
            throw ControlError("invalidState", "Check existing pins and categories in Settings.")
        }
        var seen = Set<String>()
        var changes = [LauncherResult.Change]()
        for (index, row) in plan.pins.enumerated() {
            let id = row.id
            guard LauncherSavedApp.isValidID(id), seen.insert(id).inserted else {
                throw ControlError("invalidID", "Invalid or duplicate app ID at pins[\(index)].")
            }
            guard let app = launcherIndex.app(id: id) else { throw ControlError("unknownApp", "App is not indexed.") }
            guard !state.hidden.contains(where: { $0.id == id }) else { throw ControlError("hidden", "App is hidden.") }
            let before = state.pins.first { $0.id == id }
            try LauncherPins.pin(id, name: app.name, in: &state.pins)
            if row.assignsCategory {
                try LauncherPins.assign(id, to: row.categoryID, categories: state.categories, in: &state.pins)
            }
            if let after = state.pins.first(where: { $0.id == id }), before != after {
                changes.append(.init(before: before, after: after))
            }
        }
        let planned = try state.revision()
        let preview = request.command == .preview
        let result = try JSONEncoder().encode(LauncherResult(dryRun: preview, revision: preview ? revision : planned,
                                                           plannedRevision: planned, changes: changes))
        if !preview && !changes.isEmpty { settings.launcherPins = state.pins }
        return result
    }

    private func manageLauncher(_ command: LauncherRequest.Command, _ args: [String]) throws {
        guard launcherIndex.hasScanned else { throw ControlError("notReady", "Wait for the launcher scan.") }
        if command == .sort { sortLauncherPins(); return }
        let id = args[0]
        let pinned = settings.launcherPins.contains { $0.id == id }
        let hidden = settings.launcherHidden.contains { $0.id == id }
        guard LauncherSavedApp.isValidID(id), pinned || hidden || launcherIndex.app(id: id) != nil else {
            throw ControlError("unknownApp", "Select an app ID from launcher inspect.")
        }
        switch command {
        case .move:
            guard pinned, let index = Int(args[1]), settings.launcherPins.indices.contains(index) else {
                throw ControlError("invalidMove", "Select a pin and a zero-based position in the pins list.")
            }
            moveLauncherPin(id: id, to: index)
        case .assign, .unassign:
            if let problem = setLauncherPinCategory(id: id, categoryID: command == .assign ? args[1] : nil) {
                throw ControlError("assignment", problem)
            }
        default:
            let action: LauncherEditAction
            switch command {
            case .pin: action = .pin
            case .unpin: action = .unpin
            case .hide: action = .hide
            case .unhide: action = .unhide
            default: throw ControlError("invalidRequest", "Unknown launcher action.")
            }
            if action == .pin && hidden { throw ControlError("hidden", "Unhide the app before pinning.") }
            if let problem = editLauncher(id: id, action: action) { throw ControlError("edit", problem) }
        }
    }
}
