import AppKit
import CoreFoundation
import CryptoKit

extension Application {
    private struct LayoutError: Error {
        let code: String
        let message: String
        let index: Int?
        init(_ code: String, _ message: String, index: Int? = nil) {
            self.code = code
            self.message = message
            self.index = index
        }
    }

    private enum LayoutChange {
        case mode(String)
        case preset(Page, Preset, Int, NSRect)

        @MainActor var result: [String:Any] {
            switch self {
            case .mode(let mode): return ["op":"mode", "mode":mode]
            case .preset(let page, _, let index, let frame):
                return ["op":"preset", "window":page.id, "preset":index, "frame":Application.geometry(frame)]
            }
        }
    }

    private static func geometry(_ frame: NSRect) -> [String:Double] {
        ["x":frame.minX, "y":frame.minY, "width":frame.width, "height":frame.height]
    }

    private func layoutState(_ presets: [Preset], invalid: Int) throws -> [String:Any] {
        let windows: [[String:Any]] = pages.map { page in
            let current = presets.firstIndex { $0.id == page.lastPreset }
            let area = presetArea(for:page)
            let minimum = page.window.minSize
            return ["id":page.id, "frame":Self.geometry(page.window.frame),
                    "visibleFrame":area.map(Self.geometry) as Any? ?? NSNull(),
                    "minimumSize":["width":minimum.width, "height":minimum.height],
                    "preset":current as Any? ?? NSNull()]
        }
        var state: [String:Any] = ["windows":windows, "mode":previewFirst ? "preview" : "copy",
                                   "presets":presets.enumerated().map { ["index":$0.offset, "name":$0.element.name] },
                                   "invalidPresetDiagnostics":invalid]
        // Bind the revision to geometry and complete preset definitions, without returning local filenames.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var digest = SHA256()
        digest.update(data:Data(layoutSession.uuidString.utf8))
        digest.update(data:try JSONSerialization.data(withJSONObject:state, options:.sortedKeys))
        digest.update(data:try encoder.encode(presets))
        state["revision"] = digest.finalize().map { String(format:"%02x", $0) }.joined()
        return state
    }

    /// Runs on the main actor with no suspension between validation and applying the changes.
    func layoutAnswer(_ op: String, request: [String:Any]) -> Data {
        var reply: [String:Any]
        do {
            reply = try layoutRequest(op, request:request)
            reply["ok"] = true
        } catch let error as LayoutError {
            reply = ["ok":false, "code":error.code, "error":error.message]
            reply["changeIndex"] = error.index
        } catch {
            reply = ["ok":false, "code":"internal", "error":"Layout state could not be encoded."]
        }
        return (try? JSONSerialization.data(withJSONObject:reply)) ??
            Data(#"{"ok":false,"code":"internal","error":"Layout reply could not be encoded."}"#.utf8)
    }

    private func layoutRequest(_ op: String, request: [String:Any]) throws -> [String:Any] {
        let sections = PresetFiles.load()
        let presets = sections.flatMap(\.presets)
        let invalid = sections.reduce(0) { $0 + $1.problems.count }
        let before = try layoutState(presets, invalid:invalid)
        if op == "layout-inspect" { return before }

        let changes: [LayoutChange]
        let dryRun: Bool
        if op == "layout-next" {
            let page: Page
            if let id = request["window"] as? String, let target = pages.first(where:{ $0.id == id }) {
                page = target
            } else if request["window"] == nil, pages.count == 1, let only = pages.first {
                page = only
            } else {
                throw LayoutError("window", "Specify an open window ID from layout inspect.")
            }
            guard let preset = followingPreset(for:page, in:presets),
                  let index = presets.firstIndex(where:{ $0.id == preset.id }) else {
                throw LayoutError("preset", "No valid presets are available.")
            }
            guard let frame = presetFrame(preset, for:page) else {
                throw LayoutError("window", "The window cannot be positioned.")
            }
            changes = [.preset(page, preset, index, frame)]
            dryRun = false
        } else {
            guard let plan = request["plan"] as? [String:Any],
                  Set(plan.keys) == ["expectedRevision","changes"],
                  let expected = plan["expectedRevision"] as? String,
                  let rows = plan["changes"] as? [[String:Any]], (1...128).contains(rows.count),
                  let preview = request["dryRun"] as? NSNumber, CFGetTypeID(preview) == CFBooleanGetTypeID() else {
                throw LayoutError("plan", "Provide expectedRevision and an array of 1 to 128 changes.")
            }
            guard expected == before["revision"] as? String else {
                throw LayoutError("stale", "Layout state changed. Inspect and replan.")
            }
            dryRun = preview.boolValue
            changes = try validateLayoutChanges(rows, presets:presets)
        }
        if !dryRun {
            for change in changes {
                switch change {
                case .mode(let mode): previewFirst = mode == "preview"
                case .preset(let page, let preset, _, let frame): apply(preset, frame:frame, to:page)
                }
            }
        }
        let after = dryRun ? before : try layoutState(presets, invalid:invalid)
        return ["dryRun":dryRun, "previousRevision":before["revision"]!, "revision":after["revision"]!,
                "changes":changes.map(\.result), "state":after]
    }

    private func validateLayoutChanges(_ rows: [[String:Any]], presets: [Preset]) throws -> [LayoutChange] {
        var sawMode = false
        var windows = Set<String>()
        return try rows.enumerated().map { index, row in
            switch row["op"] as? String {
            case "mode":
                guard Set(row.keys) == ["op","mode"], let mode = row["mode"] as? String,
                      ["copy","preview"].contains(mode), !sawMode else {
                    throw LayoutError("change", "Specify copy or preview in at most one mode change.", index:index)
                }
                sawMode = true
                return .mode(mode)
            case "preset":
                guard Set(row.keys) == ["op","window","preset"], let id = row["window"] as? String,
                      let page = pages.first(where:{ $0.id == id }), windows.insert(id).inserted else {
                    throw LayoutError("window", "Specify an open window ID once per plan.", index:index)
                }
                guard let number = row["preset"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                      let position = Int(exactly:number.doubleValue), presets.indices.contains(position) else {
                    throw LayoutError("preset", "Specify a preset index from layout inspect.", index:index)
                }
                let preset = presets[position]
                guard let frame = presetFrame(preset, for:page) else {
                    throw LayoutError("window", "The window cannot be positioned.", index:index)
                }
                return .preset(page, preset, position, frame)
            default:
                throw LayoutError("change", "Each change must have op mode or preset.", index:index)
            }
        }
    }
}
