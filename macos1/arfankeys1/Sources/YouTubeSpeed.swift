import AppKit

/// Runs JavaScript in the YouTube tab of Google Chrome, for what YouTube has no shortcut for.
/// Needs Chrome's View > Developer > Allow JavaScript from Apple Events, and macOS Automation permission.
enum ChromeYouTube {
    static let bundleID = "com.google.Chrome"
    private static let queue = DispatchQueue(label: "ArfanKeys1.ChromeYouTube")

    enum Failure: Error {
        case chromeNotRunning, noYouTubeTab, javaScriptOff, notAllowed, other(String)

        var message: String {
            switch self {
            case .chromeNotRunning: "Google Chrome is not open"
            case .noYouTubeTab: "No YouTube tab is showing in Chrome"
            case .javaScriptOff: "Turn on View > Developer > Allow JavaScript from Apple Events in Chrome"
            case .notAllowed: "Allow ArfanKeys1 to control Google Chrome in System Settings > Privacy & Security > Automation"
            case .other(let text): text
            }
        }
    }

    /// Runs `javaScript` in the active tab of the first Chrome window showing YouTube; replies on the main queue.
    static func run(_ javaScript: String, completion: @escaping (Result<String, Failure>) -> Void) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            return completion(.failure(.chromeNotRunning))
        }
        let quoted = javaScript.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        tell application id "\(bundleID)"
            repeat with w in windows
                set t to active tab of w
                if URL of t contains "youtube.com/" then return (execute t javascript "\(quoted)") as text
            end repeat
        end tell
        return "no-tab"
        """
        queue.async {
            var error: NSDictionary?
            let output = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue
            let result: Result<String, Failure>
            if let error {
                let number = error[NSAppleScript.errorNumber] as? Int
                let text = error[NSAppleScript.errorMessage] as? String ?? "Chrome did not run the script"
                result = .failure(number == -1743 ? .notAllowed : text.contains("JavaScript") ? .javaScriptOff : .other(text))
            } else if output == "no-tab" {
                result = .failure(.noYouTubeTab)
            } else {
                result = .success(output ?? "")
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
}

/// A slider that sets the YouTube playback speed, snapping to a few chosen speeds.
final class YouTubeSpeedControl: NSView {
    static let speeds: [Double] = [0.7, 0.9, 1, 1.35, 1.7, 2]

    // Material Symbols speed, from the Iconify API.
    private static let icon: NSImage? = {
        let image = NSImage(data: Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path fill="currentColor" d="M10.45 15.5q.625.625 1.575.588T13.4 15.4l4.225-6.325q.225-.35-.062-.638t-.638-.062L10.6 12.6q-.65.45-.712 1.363t.562 1.537M5.1 20q-.55 0-1.012-.238t-.738-.712q-.65-1.175-1-2.437T2 14q0-2.075.788-3.9t2.137-3.175T8.1 4.788T12 4q2.05 0 3.85.775T19 6.888t2.15 3.125t.825 3.837q.025 1.375-.312 2.688t-1.038 2.512q-.275.475-.737.713T18.874 20z"/></svg>"#.utf8))
        image?.isTemplate = true
        return image
    }()

    typealias Runner = (String, @escaping (Result<String, ChromeYouTube.Failure>) -> Void) -> Void
    private let run: Runner
    private var requestID = 0
    private var confirmedSpeed: Double = 1
    let slider = NSSlider()
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "1×")

    init(run: @escaping Runner = ChromeYouTube.run) {
        self.run = run
        super.init(frame: .zero)
        let cell = FilledSliderCell()
        // YouTube red sets it apart from the volume slider.
        cell.fillColor = NSColor(srgbRed: 1, green: 0, blue: 0.2, alpha: 1)
        slider.cell = cell
        slider.minValue = 0
        slider.maxValue = Double(Self.speeds.count - 1)
        slider.numberOfTickMarks = Self.speeds.count
        slider.allowsTickMarkValuesOnly = true
        slider.controlSize = .small
        // One script per change, sent when the knob is let go.
        slider.isContinuous = false
        slider.target = self
        slider.action = #selector(changeSpeed)
        slider.setAccessibilityLabel("YouTube playback speed")
        iconView.image = Self.icon
        iconView.contentTintColor = .labelColor
        iconView.imageScaling = .scaleProportionallyUpOrDown
        label.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        label.textColor = .labelColor
        label.alignment = .right
        [iconView, slider, label].forEach(addSubview)
        show(1)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        let iconSide: CGFloat = 22, labelWidth: CGFloat = 46
        iconView.frame = NSRect(x: 0, y: bounds.midY - iconSide / 2, width: iconSide, height: iconSide)
        label.frame = NSRect(x: bounds.maxX - labelWidth, y: bounds.midY - 9, width: labelWidth, height: 18)
        slider.frame = NSRect(x: iconSide + 6, y: 0, width: max(1, bounds.width - iconSide - labelWidth - 10), height: bounds.height)
    }

    /// Picks up the speed the video already plays at.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        requestID += 1
        guard window != nil else { return }
        let request = requestID
        run("String(document.querySelector('video')?.playbackRate ?? '')") { [weak self] result in
            guard let self, self.requestID == request else { return }
            if case .success(let text) = result, let speed = Double(text), speed.isFinite, speed > 0 {
                self.confirmedSpeed = speed
                self.show(speed)
            }
        }
    }

    @objc private func changeSpeed() {
        let speed = Self.speeds[Int(slider.doubleValue.rounded())]
        requestID += 1
        let request = requestID
        run("(() => { const v = document.querySelector('video'); if (!v) return 'none'; v.playbackRate = \(speed); return String(v.playbackRate) })()") { [weak self] result in
            guard let self, self.requestID == request else { return }
            switch result {
            case .success(let text):
                guard let actual = Double(text), actual.isFinite, actual > 0 else {
                    self.fail("This YouTube page has no video")
                    return
                }
                self.confirmedSpeed = actual
                self.show(actual)
            case .failure(let failure): self.fail(failure.message)
            }
        }
    }

    private func show(_ speed: Double) {
        let nearest = Self.speeds.indices.min { abs(Self.speeds[$0] - speed) < abs(Self.speeds[$1] - speed) } ?? 2
        slider.doubleValue = Double(nearest)
        label.stringValue = Self.format(speed)
        toolTip = "YouTube speed: \(Self.format(speed))"
    }

    private func fail(_ message: String) {
        show(confirmedSpeed)
        NSSound.beep()
        toolTip = message
    }

    static func format(_ speed: Double) -> String {
        (speed.rounded() == speed ? String(Int(speed)) : String(format: "%g", speed)) + "×"
    }
}
