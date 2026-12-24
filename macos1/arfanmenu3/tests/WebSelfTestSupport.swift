#if SELFTEST
import AppKit
import WebKit

/// What every offscreen page self-test does: find the page sources, wait for
/// something, run JavaScript, and save a picture of the page into `build/`.
@MainActor
enum WebSelfTest {
    /// `Resources/Web` in the source tree, which the self-tests load pages from.
    static let webRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Web")
    /// The app folder's `build/`, where the test pictures go.
    static let buildFolder = webRoot.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build")

    /// Runs the run loop until `condition` holds, for up to eight seconds.
    static func wait(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(8)
        while !condition() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    }

    /// The script's value in the page. An exception or a timeout goes to `report`.
    static func evaluate(_ script: String, in view: WKWebView, report: (String) -> Void) -> Any? {
        var finished = false
        var result: Any?
        var failure: String?
        view.evaluateJavaScript(script) { value, error in
            failure = error?.localizedDescription
            result = value; finished = true
        }
        wait { finished }
        if let failure { report(failure) } else if !finished { report("JavaScript timed out") }
        return result
    }

    /// Saves the page as `build/<name>-test.png`, to look at after a run.
    static func savePicture(of view: WKWebView, as name: String) {
        var done = false
        view.takeSnapshot(with: nil) { image, _ in
            if let tiff = image?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: buildFolder.appendingPathComponent("\(name)-test.png"))
            }
            done = true
        }
        wait { done }
    }
}
#endif
