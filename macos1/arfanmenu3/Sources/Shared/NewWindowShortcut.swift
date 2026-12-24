import CoreGraphics
import Foundation

/// Which key press opens a new window in the clicked application.
///
/// ⌘N is the Cocoa standard, but the VS Code family binds it to "new file" and
/// puts "new window" on ⌘⇧N, so a middle click on their Dock icon has to send
/// the shifted form to mean the same thing everywhere.
enum NewWindowShortcut {
    private static let keyN: CGKeyCode = 45

    static let command = KeyShortcut(keyCode: keyN, modifiers: .maskCommand)
    static let commandShift = KeyShortcut(keyCode: keyN, modifiers: [.maskCommand, .maskShift])

    /// Bundle identifiers of the VS Code family, lowercased.
    private static let shiftedBundleIDs: Set<String> = [
        "com.microsoft.vscode",                 // Visual Studio Code
        "com.microsoft.vscodeinsiders",         // Visual Studio Code — Insiders
        "com.microsoft.vscodeexploration",
        "com.visualstudio.code.oss",            // Code - OSS
        "com.vscodium",                         // VSCodium
        "com.vscodium.vscodium",
        "com.todesktop.230313mzl4w4u92",        // Cursor
        "com.exafunction.windsurf",             // Windsurf
        "dev.zed.zed",                          // Zed
        "dev.zed.zed-preview",
        "com.google.android.studio",            // IntelliJ-family: ⌘⇧N is New Window
        "com.trae.app",
    ]

    /// A name is all the Dock gives for an application that is not running, so
    /// the family is also recognised by how these apps are called.
    private static let shiftedNameFragments = ["visual studio code", "vscodium", "code - oss", "cursor", "windsurf", "trae", "zed"]

    static func shortcut(bundleIdentifier: String?, localizedName: String?) -> KeyShortcut {
        if let id = bundleIdentifier?.lowercased(), shiftedBundleIDs.contains(id) { return commandShift }
        if let name = localizedName?.lowercased(), shiftedNameFragments.contains(where: { name == $0 || name.hasPrefix($0 + " ") }) {
            return commandShift
        }
        return command
    }
}
