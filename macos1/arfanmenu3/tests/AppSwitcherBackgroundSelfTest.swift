#if SELFTEST
import AppKit

@MainActor
enum AppSwitcherBackgroundSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) { if !condition() { failures.append("Switcher background: " + message) } }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("switcher-images-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SwitcherImageProtocol.self]
        let store = AppSwitcherBackgroundStore(directory: folder, downloadConfiguration: configuration)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3200, pixelsHigh: 160,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        NSColor.systemBlue.setFill(); NSRect(x: 0, y: 0, width: 3200, height: 160).fill()
        NSGraphicsContext.restoreGraphicsState()
        let png = bitmap.representation(using: .png, properties: [:])!
        SwitcherImageProtocol.png = png
        do { try store.save(png, source: "Selected image.png") } catch { failures.append("Valid image rejected: \(error)") }
        expect(store.image?.width == 2400 && store.image?.height == 120, "normalizes large images to 2400 pixels")
        // A Retina screenshot is 144 dpi: half as many points as pixels.
        let retina = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1600, pixelsHigh: 100,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        retina.size = NSSize(width: 800, height: 50)
        let sized = try? AppSwitcherBackgroundStore.normalizedPNG(retina.representation(using: .png, properties: [:])!)
        expect(sized.flatMap(NSBitmapImageRep.init(data:))?.pixelsWide == 1600, "keeps every pixel of a high-density image, without enlarging it")
        let restored = AppSwitcherBackgroundStore(directory: folder)
        expect(restored.image != nil && restored.source == "Selected image.png", "image and source survive a new store without network")
        expect((try? store.save(Data("not an image".utf8), source: "bad")) == nil && store.source == "Selected image.png", "invalid data preserves previous image")
        expect((try? store.save(Data(repeating: 0, count: AppSwitcherBackgroundStore.maximumBytes + 1), source: "large")) == nil && store.source == "Selected image.png", "oversized input preserves previous image")
        for text in ["http://example.com/image.png", "file:///tmp/image.png", "https://user:secret@example.com/image.png", "javascript:alert(1)", "https://"] {
            expect(AppSwitcherBackgroundStore.imageURL(text) == nil, "rejects unsupported or credential-bearing URL")
            expect((try? BridgeRequest.decode(type: "appSwitcher.backgroundURL", payload: ["url": text])) == nil, "bridge rejects invalid image URL")
        }
        expect(AppSwitcherBackgroundStore.imageURL("  https://example.com/image.png  ") != nil, "trims valid URL input")
        func load(_ path: String, succeeds: Bool) {
            var finished = false, success = false
            let previous = store.source
            store.load(url: URL(string: "https://switcher.test/" + path)!) { result in
                success = (try? result.get()) != nil; finished = true
            }
            expect(store.loading, "download publishes loading state")
            let deadline = Date().addingTimeInterval(4)
            while !finished && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
            expect(finished && success == succeeds && !store.loading, "\(path) completes with expected download result")
            if !succeeds { expect(store.source == previous, "\(path) retains previous background") }
        }
        load("valid", succeeds: true)
        expect(store.source == "https://switcher.test/valid", "downloaded image source is persisted")
        load("not-image", succeeds: false)
        load("not-found", succeeds: false)
        load("oversized-header", succeeds: false)
        load("oversized-stream", succeeds: false)
        expect((try? store.remove()) != nil && store.image == nil && store.source.isEmpty, "removing clears the image and its source")
        expect(AppSwitcherBackgroundStore(directory: folder).image == nil, "a removed image does not come back in a new store")

        var custom = AppSwitcherConfiguration(); custom.mode = .autoHide; custom.iconSize = 47
        let menu = AppSwitcherSettingsMenu().make(configuration: custom, hasImage: true)
        expect(menu.items.map(\.title) == ["Sort windows", "Window names", "Cycle Full-Screen Windows", "Cycle Windows with ⌘`", "", "Visibility", "Edge", "Alignment", "Background", "Icon size", "", "App count", "Hover usage", "All settings…", "", "Quit ArfanMenu3", "Restart ArfanMenu3"], "background menu has requested order and separators")
        expect(menu.items[5].submenu?.items.first(where: { $0.state == .on })?.title == "Auto-hide", "menu checks the saved visibility")
        expect(menu.items[6].submenu?.items.first(where: { $0.state == .on })?.title == "Right", "menu checks the saved edge")
        expect(menu.items[9].submenu?.items.first(where: { $0.state == .on })?.title == "47 pt", "menu includes custom saved icon sizes")
        let cycleMenu = AppSwitcherSettingsMenu().make(configuration: custom, hasImage: true,
                                                       cycling: .init(enabled: true, sort: .columns, heldByCenter: true))
        let orders = cycleMenu.items[3].submenu?.items ?? []
        expect(orders.prefix(4).map(\.title) == ["Stacks", "Left to right", "Top to bottom", "Recently used"], "the ⌘` menu lists the four orders")
        expect(orders.first(where: { $0.state == .on })?.title == "Top to bottom", "the ⌘` menu checks the saved order")
        expect(orders.last?.isEnabled == false && orders.last?.title.contains("center switcher") == true, "the ⌘` menu says when the center switcher holds it")
        expect(orders.contains { $0.title == "Also for Dock and App Switcher" && $0.state == .on }, "the ⌘` menu shares its order by default")
        expect(cycleMenu.items[0].submenu?.items.first.map { $0.title == "Top to bottom" && !$0.isEnabled } == true,
               "Sort windows follows the ⌘` order while it is shared")
        let ownMenu = AppSwitcherSettingsMenu().make(configuration: custom, hasImage: true, cycling: .init(enabled: true, sort: .stacks, shared: false))
        expect(ownMenu.items[0].submenu?.items.map(\.title) == ["Stacks", "Left to right", "Top to bottom", "App order", "Name"],
               "Sort windows offers its own orders when not shared")
        let offMenu = AppSwitcherSettingsMenu().make(configuration: custom, hasImage: true, cycling: .init(enabled: false, sort: .stacks))
        expect(offMenu.items[3].submenu?.items.first(where: { $0.state == .on })?.title == "Off", "the ⌘` menu checks Off while cycling is off")
        expect(AppSwitcherSettingsMenu.cycling("windowCycleSort:stacks").map { $0.enabled && $0.sort == .stacks } == true, "choosing an order turns cycling on")
        expect(AppSwitcherSettingsMenu.cycling("windowCycleOff").map { !$0.enabled && $0.sort == nil } == true, "Off turns cycling off")
        expect(AppSwitcherSettingsMenu.cycling("windowCycleSort:name") == nil && AppSwitcherSettingsMenu.applying("windowCycleOff", to: custom) == nil,
               "⌘` choices are only window cycling's")
        let onDemand = AppSwitcherSettingsMenu.applying("mode:onDemand", to: custom)
        expect(onDemand?.mode == .onDemand && onDemand?.edge == custom.edge && onDemand?.iconSize == 47, "mode:onDemand updates only visibility")
        expect(AppSwitcherSettingsMenu.applying("mode:sometimes", to: custom) == nil, "invalid visibility is rejected")
        let quit = menu.items[menu.items.count - 2], restart = menu.items[menu.items.count - 1]
        expect(quit.attributedTitle?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .systemRed, "Quit is red")
        expect(quit.image?.isTemplate == false && restart.image?.isTemplate == true, "Quit has a red symbol and Restart a plain one")
        expect(quit.asksToShowImage && restart.asksToShowImage, "menu symbols ask to be shown on macOS 27")
        expect(AppSwitcherSettingsMenu.applying("restart", to: custom) == nil && AppSwitcherSettingsMenu.applying("quit", to: custom) == nil, "restart and quit change no switcher setting")
        for (selection, verify) in [
            ("edge:left", { (c: AppSwitcherConfiguration) in c.edge == .left }),
            ("alignment:end", { c in c.alignment == .end }),
            ("iconSize:64", { c in c.iconSize == 64 }),
            ("windowSort:name", { c in c.windowSort == .name }),
            ("backgroundMode:image", { c in c.backgroundMode == .image }),
            ("showAppCount", { c in c.showAppCount }),
            ("cycleFullScreen", { c in !c.cycleFullScreen }),
            ("windowNames:folder", { c in c.windowNames == .folder }),
        ] {
            let changed = AppSwitcherSettingsMenu.applying(selection, to: custom)
            expect(changed.map(verify) == true && changed?.mode == .autoHide, "\(selection) updates only its setting")
        }
        custom.backgroundMode = .image
        expect(AppSwitcherSettingsMenu.applying("material:sidebar", to: custom)?.backgroundMode == .material, "choosing a material restores translucency")
        expect(AppSwitcherSettingsMenu.applying("iconSize:200", to: custom) == nil, "invalid icon size is rejected")
        for edge in [AppSwitcherConfiguration.Edge.left, .right, .top, .bottom] {
            let screen = CGRect(x: -1200, y: 100, width: 1200, height: 800)
            let icon = CGRect(x: -1160, y: 840, width: 40, height: 40)
            let label = AppSwitcherPanelManager.hoverFrame(icon: icon, size: CGSize(width: 210, height: 28), edge: edge, screen: screen)
            expect(screen.contains(label), "\(edge) hover label remains within display bounds")
        }
        expect((try? BridgeRequest.decode(type: "appSwitcher.hover", payload: [:])) == .appSwitcherHover(nil), "empty hover dismisses label")
        expect((try? BridgeRequest.decode(type: "appSwitcher.hover", payload: ["bundleID": "test", "rect": ["x": 0, "y": 0, "width": true, "height": 40]])) == nil, "hover rejects boolean dimensions")
        return failures
    }
}

private final class SwitcherImageProtocol: URLProtocol, @unchecked Sendable {
    static var png = Data()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "switcher.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.lastPathComponent
        let size = path == "oversized-header" ? "\(25 * 1024 * 1024 + 1)" : "-1"
        let response = HTTPURLResponse(url: request.url!, statusCode: path == "not-found" ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Length": size])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let data = path == "valid" ? Self.png : path == "oversized-stream" ? Data(repeating: 0, count: 25 * 1024 * 1024 + 1) : Data("not an image".utf8)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
#endif
