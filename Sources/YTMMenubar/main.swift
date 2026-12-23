// A menu bar player for ytm-rs. It drives ytm-rs over its local remote-control WebSocket
// (Settings › Stream Deck in ytm-rs): ytm-rs still does all the playing.

import AppKit

/// Cover art, downloaded small and kept in memory only.
final class Covers {
    let cache = NSCache<NSString, NSImage>()
    /// Each cover's most vivid colour, or none for a grey cover.
    var colors: [String: NSColor] = [:]
    var loading = Set<String>()
    let session: URLSession
    var onLoad: (String) -> Void = { _ in }

    init(session: URLSession) {
        self.session = session
        cache.totalCostLimit = 4 << 20
    }

    /// The cover if it's here; otherwise starts fetching it and returns nil.
    func image(_ url: String?) -> NSImage? {
        guard let url else { return nil }
        if let image = cache.object(forKey: url as NSString) { return image }
        guard loading.insert(url).inserted, let small = URL(string: smallCoverURL(url)) else { return nil }
        session.dataTask(with: small) { [weak self] data, _, _ in
            guard let self else { return }
            self.loading.remove(url)
            guard let data, let image = Covers.square(data, pixels: 96) else { return }
            self.cache.setObject(image, forKey: url as NSString, cost: 96 * 96 * 4)
            self.colors[url] = image.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(Covers.vividColor)
            self.onLoad(url)
        }.resume()
        return nil
    }

    /// Centre-cropped (video thumbnails are 16:9) and scaled to `pixels` square: 48 pt at 2x.
    static func square(_ data: Data, pixels: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let side = min(image.width, image.height)
        let crop = CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)
        guard let square = image.cropping(to: crop),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(square, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        guard let small = context.makeImage() else { return nil }
        return NSImage(cgImage: small, size: NSSize(width: pixels / 2, height: pixels / 2))
    }

    /// The most vivid of an 8x8 shrink of the cover, made light enough to read in dark mode
    /// and dark enough in light mode. Nil for a mostly grey cover.
    static func vividColor(_ image: CGImage) -> NSColor? {
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let colors: [NSColor] = stride(from: 0, to: pixels.count, by: 4).map { i in
            let red = CGFloat(pixels[i]) / 255, green = CGFloat(pixels[i + 1]) / 255, blue = CGFloat(pixels[i + 2]) / 255
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        }
        func vividness(_ color: NSColor) -> CGFloat { color.saturationComponent * color.brightnessComponent }
        guard let best = colors.max(by: { vividness($0) < vividness($1) }),
              best.saturationComponent > 0.25, best.brightnessComponent > 0.2 else { return nil }
        let hue = best.hueComponent, saturation = best.saturationComponent
        return Colors.pair(light: NSColor(hue: hue, saturation: max(saturation, 0.5), brightness: 0.55, alpha: 1),
                           dark: NSColor(hue: hue, saturation: min(saturation, 0.55), brightness: 0.95, alpha: 1))
    }
}

final class Player: NSObject, NSWindowDelegate {
    var snapshot: Snapshot?
    /// When `snapshot.position` was true, to move the time on between snapshots.
    var snapshotTime = Date()
    let link = RemoteLink()
    lazy var covers = Covers(session: link.session)
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    // The popup's views exist only while it's open.
    var panel: PopupPanel?
    var root: PlayerView?
    var tick: Timer?
    var closedAt = Date.distantPast
    /// Watches for clicks on the icon while the popup is open (macOS 27).
    var iconClicks: Any?

    func start() {
        statusItem.button?.image = statusIcon()
        statusItem.button?.toolTip = "ytm-rs"
        if #available(macOS 27.0, *) {
            statusItem.expandedInterfaceDelegate = self
        } else {
            statusItem.button?.target = self
            statusItem.button?.action = #selector(toggle)
        }
        covers.onLoad = { [weak self] url in self?.coverLoaded(url) }
        link.onSnapshot = { [weak self] snapshot in self?.apply(snapshot) }
        link.connect()
    }

    func send(_ text: String) { link.send(text) }

    /// The playing song's cover colour, once its cover has loaded.
    func coverColor() -> NSColor? { snapshot?.coverURL.flatMap { covers.colors[$0] } }

    func seek(to seconds: Double) {
        snapshot?.position = Int(seconds)
        snapshotTime = Date()
        root?.seek.needsDisplay = true
        send(command("seek", value: (seconds * 10).rounded() / 10))
    }

    func jump(row: Int) {
        guard let items = snapshot?.upNext, items.indices.contains(row) else { return }
        send(command("jump", value: items[row].index, id: items[row].id))
    }

    /// The position, moved on locally while playing; whole seconds as ytm-rs sends them.
    func shownPosition() -> Int {
        guard let snapshot else { return 0 }
        guard snapshot.playing else { return snapshot.position }
        return min(snapshot.duration, snapshot.position + Int(Date().timeIntervalSince(snapshotTime)))
    }

    /// While closed this only stores the snapshot. While open it redraws just what changed.
    func apply(_ new: Snapshot?) {
        let old = snapshot
        snapshot = new
        snapshotTime = Date()
        guard let root else { return }
        guard let old, let new else {
            root.showConnected()
            fitPanel()
            root.header.needsDisplay = true
            root.seek.needsDisplay = true
            root.table.reloadData()
            updateTick()
            return
        }
        if old.upNext != new.upNext {
            root.table.reloadData()
            root.table.refreshHover()
        }
        if old.upNext.count != new.upNext.count { root.needsDisplay = true }
        if old.title != new.title || old.artist != new.artist || old.coverURL != new.coverURL
            || old.playing != new.playing || old.liked != new.liked || old.shuffle != new.shuffle || old.repeatMode != new.repeatMode {
            root.header.needsDisplay = true
        }
        if old.position != new.position || old.duration != new.duration || old.playing != new.playing {
            root.seek.needsDisplay = true
        }
        updateTick()
    }

    /// A one-second tick, only while open and playing. Each snapshot pushes it back a
    /// second, so it fires only when snapshots stall.
    func updateTick() {
        guard root != nil, snapshot?.playing == true else {
            tick?.invalidate()
            tick = nil
            return
        }
        if let tick {
            tick.fireDate = Date().addingTimeInterval(1.05)
            return
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.root?.seek.needsDisplay = true }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        tick = timer
    }

    func coverLoaded(_ url: String) {
        guard let root else { return }
        if snapshot?.coverURL == url {
            root.header.needsDisplay = true
            root.seek.needsDisplay = true
        }
        root.table.enumerateAvailableRowViews { rowView, _ in
            if let row = rowView.view(atColumn: 0) as? QueueRowView, row.item?.coverURL == url { row.needsDisplay = true }
        }
    }

    @objc func toggle() {
        if panel != nil { return close() }
        // The click that took focus from the popup already closed it.
        if Date().timeIntervalSince(closedAt) < 0.3 { return }
        open()
    }

    /// Full height with a song, shorter while ytm-rs is away.
    var panelHeight: CGFloat {
        if snapshot == nil { return Layout.offlineHeight }
        return upNextCollapsed ? Layout.collapsedHeight : Layout.height
    }

    /// Remembered across launches.
    var upNextCollapsed: Bool {
        get { UserDefaults.standard.bool(forKey: "upNextCollapsed") }
        set { UserDefaults.standard.set(newValue, forKey: "upNextCollapsed") }
    }

    func toggleUpNext() {
        upNextCollapsed.toggle()
        root?.showConnected()
        fitPanel()
    }

    func open() {
        guard let button = statusItem.button?.window?.frame else { return }
        let height = panelHeight
        let root = PlayerView(player: self, height: height)
        let panel = PopupPanel(contentRect: NSRect(x: 0, y: 0, width: Layout.width, height: height),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.delegate = self
        panel.contentView = glassBackground(holding: root)

        let screen = (statusItem.button?.window?.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(button.midX - Layout.width / 2, screen.minX + 4), screen.maxX - Layout.width - 4)
        panel.setFrameOrigin(NSPoint(x: x, y: button.minY - 4 - height))
        self.panel = panel
        self.root = root
        root.table.reloadData()
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        // Before macOS 27. A turn later: the button clears its own highlight once the click ends.
        DispatchQueue.main.async { self.statusItem.button?.highlight(self.panel != nil) }
        updateTick()
        link.connect()
        if #available(macOS 27.0, *) { closeOnIconClick() }
    }

    /// macOS 27 doesn't end the session on a quick click on the icon. The menu bar is
    /// another process, so that click only shows up in a global monitor.
    func closeOnIconClick() {
        iconClicks = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            guard let self, self.statusItem.button?.window?.frame.contains(NSEvent.mouseLocation) == true else { return }
            self.close()
        }
    }

    /// Grow or shrink from the bottom when ytm-rs comes or goes or Up Next folds, the top staying under the icon.
    func fitPanel() {
        guard let panel, panel.frame.height != panelHeight else { return }
        var frame = panel.frame
        frame.origin.y += frame.height - panelHeight
        frame.size.height = panelHeight
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(frame, display: true)
        } completionHandler: {
            panel.invalidateShadow()
        }
    }

    /// Starts ytm-rs, or brings its window forward if it's running.
    func openYTMRS() {
        close()
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "io.github.grapedjuice.ytm-rs") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func close() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 0 } completionHandler: { panel.orderOut(nil) }
        panel.delegate = nil
        self.panel = nil
        statusItem.button?.highlight(false)
        if let iconClicks { NSEvent.removeMonitor(iconClicks) }
        iconClicks = nil
        // Calls close() again through the delegate, which then has no panel to close.
        if #available(macOS 27.0, *) { statusItem.expandedInterfaceSession?.cancel() }
        root = nil
        updateTick()
        closedAt = Date()
        // Give the freed view bitmaps' pages back. Malloc keeps freed large blocks for reuse,
        // and Core Animation lets go of the last frame a moment after the window goes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
    }

    // Gone as soon as you click elsewhere, like a menu.
    func windowDidResignKey(_ notification: Notification) { close() }
}

/// macOS 27 highlights the icon only while a session is on, and says when to open and close.
@available(macOS 27.0, *)
extension Player: NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) {
        // The click that closed the popup can also start a session.
        if Date().timeIntervalSince(closedAt) < 0.3 { return expandedInterfaceSession.cancel() }
        open()
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) { close() }
}

/// A play mark in a ring, as a template image (macOS tints it for the menu bar).
func statusIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
        NSColor.black.set()
        let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1.2, dy: 1.2))
        ring.lineWidth = 1.4
        ring.stroke()
        let play = NSBezierPath()
        play.move(to: NSPoint(x: 6.4, y: 5))
        play.line(to: NSPoint(x: 6.4, y: 13))
        play.line(to: NSPoint(x: 12.9, y: 9))
        play.close()
        play.fill()
        return true
    }
    image.isTemplate = true
    return image
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let player = Player()
player.start()
app.run()
