import Foundation

/// Presentation uses metadata; categories never change layout identity or selection.
enum LayoutCatalog {
    struct Group {
        var name: String
        var layouts: [KeyboardLayout]
    }

    static func groups(_ layouts: [KeyboardLayout]) -> [Group] {
        Dictionary(grouping: layouts, by: { $0.category ?? "Other" }).map { name, layouts in
            Group(name: name, layouts: layouts.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            })
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

// Foundation for future conditional layouts. No workspace observer, configuration
// loader, or automatic switching uses these types yet.
struct LayoutApplicationContext {
    var frontmostBundleID: String?
    var runningBundleIDs: Set<String> = []
}

enum LayoutApplicationCondition {
    case frontmost(bundleID: String)
    case running(bundleID: String)

    func matches(_ context: LayoutApplicationContext) -> Bool {
        switch self {
        case .frontmost(let id): return !id.isEmpty && context.frontmostBundleID == id
        case .running(let id): return !id.isEmpty && context.runningBundleIDs.contains(id)
        }
    }
}

struct LayoutSelectionRule {
    var layoutID: String
    /// All conditions must match; separate rules can express alternatives.
    var conditions: [LayoutApplicationCondition]
    var priority = 0
    var enabled = true
}

enum LayoutSelectionResolver {
    /// Pure resolution keeps a future automatic selection separate from the user's
    /// manual fallback and recent history. Higher priority wins, then rule order.
    static func resolve(manualID: String, availableIDs: Set<String>,
                        rules: [LayoutSelectionRule], context: LayoutApplicationContext) -> String {
        let matches = rules.enumerated().filter { _, rule in
            rule.enabled && availableIDs.contains(rule.layoutID) && !rule.conditions.isEmpty
                && rule.conditions.allSatisfy { $0.matches(context) }
        }.sorted {
            $0.element.priority == $1.element.priority
                ? $0.offset < $1.offset : $0.element.priority > $1.element.priority
        }
        return matches.first?.element.layoutID ?? manualID
    }
}
