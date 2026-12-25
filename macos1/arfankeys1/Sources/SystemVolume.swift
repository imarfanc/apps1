import AppKit
import CoreAudio

/// A native control a layout places in a key's cell.
enum SystemControl: String, CaseIterable {
    case volume, mute
    case youtubeSpeed = "youtube-speed"

    func makeView() -> NSView {
        switch self {
        case .volume: return SystemVolumeSlider()
        case .mute: return SystemMuteButton()
        case .youtubeSpeed: return YouTubeSpeedControl()
        }
    }
}

/// Uses the current output device; fixed-volume outputs leave the controls disabled.
private enum SystemVolume {
    static func address(_ selector: AudioObjectPropertySelector, element: UInt32 = 0) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
    }

    static func output() -> AudioDeviceID? {
        var property = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                  mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        return device
    }

    /// The main element when it is settable, otherwise the left and right channels.
    static func elements(_ selector: AudioObjectPropertySelector, _ device: AudioDeviceID) -> [UInt32] {
        let available = [UInt32(0), 1, 2].filter { element in
            var property = address(selector, element: element)
            var writable = DarwinBoolean(false)
            return AudioObjectHasProperty(device, &property)
                && AudioObjectIsPropertySettable(device, &property, &writable) == noErr && writable.boolValue
        }
        return available.contains(0) ? [0] : available
    }

    static func get<T: Numeric>(_ selector: AudioObjectPropertySelector, as _: T.Type) -> [T]? {
        guard let device = output() else { return nil }
        let values: [T] = elements(selector, device).compactMap { element in
            var property = address(selector, element: element)
            var value: T = 0
            var size = UInt32(MemoryLayout<T>.size)
            let status = withUnsafeMutableBytes(of: &value) {
                AudioObjectGetPropertyData(device, &property, 0, nil, &size, $0.baseAddress!)
            }
            return status == noErr ? value : nil
        }
        return values.isEmpty ? nil : values
    }

    static func set<T: Numeric>(_ selector: AudioObjectPropertySelector, _ value: T) {
        guard let device = output() else { return }
        for element in elements(selector, device) {
            var property = address(selector, element: element)
            _ = withUnsafeBytes(of: value) {
                AudioObjectSetPropertyData(device, &property, 0, nil, UInt32($0.count), $0.baseAddress!)
            }
        }
    }

    static func read() -> Double? {
        get(kAudioDevicePropertyVolumeScalar, as: Float32.self).map { Double($0.reduce(0, +)) / Double($0.count) * 100 }
    }

    static func write(_ percent: Double) {
        set(kAudioDevicePropertyVolumeScalar, Float32(percent / 100))
        // A positive volume should also restore sound if the device was muted.
        if percent > 0 { setMuted(false) }
    }

    /// Nil when the output has no mute control.
    static func isMuted() -> Bool? { get(kAudioDevicePropertyMute, as: UInt32.self).map { $0.contains { $0 != 0 } } }
    static func setMuted(_ muted: Bool) { set(kAudioDevicePropertyMute, UInt32(muted ? 1 : 0)) }
}

/// Other apps and the volume keys change the output too, so a control rereads it once a second while on screen.
private final class Poller {
    private var timer: Timer?

    func update(for view: NSView, _ refresh: @escaping () -> Void) {
        timer?.invalidate()
        timer = nil
        guard view.window != nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in refresh() }
    }

    deinit { timer?.invalidate() }
}

/// Draws the track and its filled part itself: the panel never becomes key,
/// and AppKit draws an inactive window's slider gray and unfilled.
final class FilledSliderCell: NSSliderCell {
    var fillColor = NSColor.controlAccentColor

    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let thickness: CGFloat = 4
        let track = isVertical
            ? NSRect(x: rect.midX - thickness / 2, y: rect.minY, width: thickness, height: rect.height)
            : NSRect(x: rect.minX, y: rect.midY - thickness / 2, width: rect.width, height: thickness)
        NSColor.labelColor.withAlphaComponent(0.2).setFill()
        NSBezierPath(roundedRect: track, xRadius: thickness / 2, yRadius: thickness / 2).fill()
        // The fill runs from the minimum end, the bottom of an upright slider, to the knob.
        let knob = knobRect(flipped: flipped)
        var fill = track
        if !isVertical {
            fill.size.width = knob.midX - track.minX
        } else if flipped {
            fill.origin.y = knob.midY
            fill.size.height = track.maxY - knob.midY
        } else {
            fill.size.height = knob.midY - track.minY
        }
        if fill.width > 0, fill.height > 0 {
            fillColor.withAlphaComponent(isEnabled ? 1 : 0.35).setFill()
            NSBezierPath(roundedRect: fill, xRadius: thickness / 2, yRadius: thickness / 2).fill()
        }
        // The default bar drawing also draws the tick marks: dots beside the track,
        // spaced over the knob's travel. rectOfTickMark is wrong for an upright slider.
        guard numberOfTickMarks > 1 else { return }
        NSColor.labelColor.withAlphaComponent(0.35).setFill()
        let half = (isVertical ? knob.height : knob.width) / 2
        for index in 0..<numberOfTickMarks {
            let step = CGFloat(index) / CGFloat(numberOfTickMarks - 1)
            let center = isVertical
                ? NSPoint(x: track.maxX + 4, y: flipped ? track.maxY - half - step * (track.height - 2 * half)
                                                        : track.minY + half + step * (track.height - 2 * half))
                : NSPoint(x: track.minX + half + step * (track.width - 2 * half), y: track.maxY + 4)
            NSBezierPath(ovalIn: NSRect(x: center.x - 1, y: center.y - 1, width: 2, height: 2)).fill()
        }
    }
}

final class SystemVolumeSlider: NSSlider {
    private let poller = Poller()
    private var tracking = false

    init() {
        super.init(frame: .zero)
        cell = FilledSliderCell()
        minValue = 0
        maxValue = 100
        numberOfTickMarks = 11
        allowsTickMarkValuesOnly = true
        isContinuous = true
        controlSize = .small
        target = self
        action = #selector(changeVolume)
        setAccessibilityLabel("System volume")
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        poller.update(for: self) { [weak self] in self?.refresh() }
    }

    override func mouseDown(with event: NSEvent) {
        tracking = true
        defer { tracking = false; refresh() }
        super.mouseDown(with: event)
    }

    // allowsTickMarkValuesOnly already snaps a drag to the nearest 10%.
    @objc private func changeVolume() {
        SystemVolume.write(doubleValue)
        toolTip = "Volume: \(Int(doubleValue))%"
    }

    private func refresh() {
        guard !tracking else { return }
        let volume = SystemVolume.read()
        isEnabled = volume != nil
        if let volume {
            doubleValue = (volume / 10).rounded() * 10
            toolTip = "Volume: \(Int(volume.rounded()))%"
        } else {
            toolTip = "Volume is controlled by the current output device"
        }
    }
}

final class SystemMuteButton: NSButton {
    // Material Symbols volume-up and volume-off, from the Iconify API.
    private static let soundOn = icon(#"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path fill="currentColor" d="M14 20.725v-2.05q2.25-.65 3.625-2.5t1.375-4.2t-1.375-4.2T14 5.275v-2.05q3.1.7 5.05 3.138T21 11.975t-1.95 5.613T14 20.725M3 15V9h4l5-5v16l-5-5zm11 1V7.95q1.175.55 1.838 1.65T16.5 12q0 1.275-.663 2.363T14 16"/></svg>"#)
    private static let soundOff = icon(#"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path fill="currentColor" d="m19.8 22.6l-3.025-3.025q-.625.4-1.325.688t-1.45.462v-2.05q.35-.125.688-.25t.637-.3L12 14.8V20l-5-5H3V9h3.2L1.4 4.2l1.4-1.4l18.4 18.4zm-.2-5.8l-1.45-1.45q.425-.775.638-1.625t.212-1.75q0-2.35-1.375-4.2T14 5.275v-2.05q3.1.7 5.05 3.138T21 11.975q0 1.325-.363 2.55T19.6 16.8m-3.35-3.35L14 11.2V7.95q1.175.55 1.838 1.65T16.5 12q0 .375-.062.738t-.188.712M12 9.2L9.4 6.6L12 4z"/></svg>"#)

    private static func icon(_ svg: String) -> NSImage? {
        let image = NSImage(data: Data(svg.utf8))
        image?.isTemplate = true
        return image
    }

    private let poller = Poller()

    init() {
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyUpOrDown
        target = self
        action = #selector(toggleMute)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        poller.update(for: self) { [weak self] in self?.refresh() }
    }

    @objc private func toggleMute() {
        guard let muted = SystemVolume.isMuted() else { return }
        SystemVolume.setMuted(!muted)
        refresh()
    }

    private func refresh() {
        let muted = SystemVolume.isMuted()
        isEnabled = muted != nil
        image = muted == true ? Self.soundOff : Self.soundOn
        // The panel never becomes key, so pick the tint instead of the inactive-window gray.
        contentTintColor = muted == nil ? .tertiaryLabelColor : muted == true ? .systemRed : .labelColor
        toolTip = muted.map { $0 ? "Unmute" : "Mute" } ?? "The current output device cannot be muted"
        setAccessibilityLabel(muted == true ? "Unmute" : "Mute")
    }
}
