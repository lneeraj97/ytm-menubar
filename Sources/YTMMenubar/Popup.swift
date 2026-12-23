// The popup's views. Plain AppKit views that draw themselves, so a snapshot redraws
// only the part that changed: the seek row once a second, the header on a new song,
// the list when the queue changes. They sit on glass (or a blur before macOS 26), so
// every color is a system one or a light/dark pair.

import AppKit

enum Colors {
    /// `dark` in dark mode (and its high-contrast form), else `light`.
    static func pair(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }

    static let card = pair(light: .white.withAlphaComponent(0.55), dark: .white.withAlphaComponent(0.08))
    static let hover = pair(light: .black.withAlphaComponent(0.05), dark: .white.withAlphaComponent(0.08))
    static let track = pair(light: .black.withAlphaComponent(0.12), dark: .white.withAlphaComponent(0.18))
    static let chip = pair(light: .black.withAlphaComponent(0.06), dark: .white.withAlphaComponent(0.10))
    /// Painted over the glass: plain glass reads mid-grey in dark mode, while the system Now
    /// Playing popup is near black. Glass's own tintColor is only a hint and can't go that dark.
    static let panel = pair(light: .clear, dark: .black.withAlphaComponent(0.75))
    static let text = NSColor.labelColor
    static let dim = NSColor.secondaryLabelColor
}

/// Two cards on the panel: Now Playing on top, Up Next below.
/// While ytm-rs is away the panel is shorter and holds one card that says so.
enum Layout {
    static let width: CGFloat = 320
    static let height: CGFloat = 538
    static let offlineHeight: CGFloat = 238
    static let panelRadius: CGFloat = 18
    static let cardRadius: CGFloat = 14
    static let nowPlaying = NSRect(x: 10, y: 10, width: 300, height: 141)
    /// Taller than the bar, filling the gap between the cover and the controls, so it's easy to grab.
    static let seek = NSRect(x: 10, y: 72, width: 300, height: 32)
    static let upNextTop: CGFloat = 161
    static let listTop: CGFloat = 195
    static let margin: CGFloat = 10
    /// Up Next folded down to its heading row.
    static let upNextHeading: CGFloat = 36
    static let collapsedHeight = upNextTop + upNextHeading + margin
    static let rowHeight: CGFloat = 42
    static let offlineCard = NSRect(x: 10, y: 10, width: 300, height: offlineHeight - 2 * margin)
    static let offlineButton = NSRect(x: 66, y: 174, width: 110, height: 30)
    static let retryButton = NSRect(x: 184, y: 174, width: 70, height: 30)
}

func drawText(_ text: String, in rect: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left, wraps: Bool = false) {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
    style.alignment = alignment
    (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                            attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
}

func textWidth(_ text: String, font: NSFont) -> CGFloat {
    ceil((text as NSString).size(withAttributes: [.font: font]).width)
}

func fillRounded(_ rect: NSRect, radius: CGFloat, _ color: NSColor) {
    color.setFill()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
}

func drawCover(_ image: NSImage?, in rect: NSRect, radius: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
    Colors.track.setFill()
    rect.fill()
    image?.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
}

func clock(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
}

private var symbolCache: [String: NSImage] = [:]

/// An SF Symbol in one colour, kept: the popup only ever uses a couple of dozen.
/// Call it while drawing, so a light/dark colour resolves to the view's appearance.
func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImage? {
    let resolved = color.usingColorSpace(.sRGB) ?? color
    let key = "\(name) \(size) \(resolved)"
    if let image = symbolCache[key] { return image }
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        .applying(NSImage.SymbolConfiguration(paletteColors: [resolved]))
    let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    symbolCache[key] = image
    return image
}

func drawSymbol(_ image: NSImage, centeredIn frame: NSRect, fraction: CGFloat = 1) {
    let origin = NSPoint(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2)
    image.draw(in: NSRect(origin: origin, size: image.size), from: .zero, operation: .sourceOver,
               fraction: fraction, respectFlipped: true, hints: nil)
}

/// The glass the popup sits on: Liquid Glass on macOS 26 and later, which follows the
/// Clear/Tinted setting and Reduce Transparency by itself; a popover blur before that.
func glassBackground(holding content: NSView) -> NSView {
    content.autoresizingMask = [.width, .height]
    if #available(macOS 26, *) {
        let glass = NSGlassEffectView(frame: content.frame)
        glass.cornerRadius = Layout.panelRadius
        glass.contentView = content
        // Without the clip a dark, nearly square backing shows past the rounded corners.
        glass.wantsLayer = true
        glass.layer?.cornerRadius = Layout.panelRadius
        glass.layer?.cornerCurve = .continuous
        glass.layer?.masksToBounds = true
        return glass
    }
    let blur = NSVisualEffectView(frame: content.frame)
    blur.material = .popover
    blur.blendingMode = .behindWindow
    blur.state = .active
    let r = Layout.panelRadius
    let mask = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { rect in
        NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
        return true
    }
    mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
    mask.resizingMode = .stretch
    blur.maskImage = mask
    blur.addSubview(content)
    return blur
}

/// A view that draws on the CPU into a bitmap and hands that to its layer. A plain
/// `draw(_:)` view, once redrawn, makes AppKit draw layers on the GPU, which costs
/// ~120 MB of graphics memory for as long as redraws keep coming (measured on macOS 27,
/// also in a 30-line test app). Subclasses still just override `draw(_:)`, and always
/// redraw whole: a bitmap this small costs less to redraw than to patch.
class BitmapView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    override func updateLayer() {
        let scale = window?.backingScaleFactor ?? 2
        guard let layer, bounds.width > 0, bounds.height > 0,
              let context = CGContext(data: nil, width: Int(bounds.width * scale), height: Int(bounds.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return }
        context.translateBy(x: 0, y: bounds.height * scale)
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        // Drawn outside AppKit's own pass, so light/dark colours need the appearance set here.
        effectiveAppearance.performAsCurrentDrawingAppearance { self.draw(self.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        layer.contents = context.makeImage()
        layer.contentsScale = scale
    }
}

final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    // The app has no menu bar of its own, so ⌘Q is caught here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "q" else {
            return super.performKeyEquivalent(with: event)
        }
        NSApp.terminate(nil)
        return true
    }

    override func cancelOperation(_ sender: Any?) { player.close() }
}

/// The whole popup: the cards, the "Up Next" heading, and the three live parts.
final class PlayerView: BitmapView {
    enum Link { case open, retry, upNext }

    unowned let player: Player
    let header: HeaderView
    let seek: SeekView
    let table: QueueTable
    let scroll = NSScrollView()
    var hovered: Link?

    init(player: Player, height: CGFloat) {
        self.player = player
        header = HeaderView(player: player)
        seek = SeekView(player: player)
        table = QueueTable(player: player)
        super.init(frame: NSRect(x: 0, y: 0, width: Layout.width, height: height))

        let listBottom = Layout.height - Layout.margin - 6
        scroll.frame = NSRect(x: 16, y: Layout.listTop, width: Layout.width - 32, height: listBottom - Layout.listTop)
        let clip = QueueClipView()
        clip.drawsBackground = false
        scroll.contentView = clip
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        table.tableColumns[0].width = scroll.contentSize.width
        for view in [header, seek, scroll] { addSubview(view) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        showConnected()
    }

    required init?(coder: NSCoder) { fatalError() }

    // The layer holds one bitmap, so redraw as the panel grows or shrinks rather than stretch it.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    func showConnected() {
        let connected = player.snapshot != nil
        for view in [header, seek] { view.isHidden = !connected }
        scroll.isHidden = !connected || player.upNextCollapsed
        hovered = nil
        needsDisplay = true
    }

    func rect(_ link: Link) -> NSRect {
        switch link {
        case .open where player.snapshot == nil: Layout.offlineButton
        case .open: .zero
        case .retry where player.snapshot == nil: Layout.retryButton
        case .retry: .zero
        case .upNext where player.snapshot == nil: .zero
        case .upNext: NSRect(x: 10, y: Layout.upNextTop, width: 300, height: Layout.upNextHeading)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRounded(bounds, radius: Layout.panelRadius, Colors.panel)
        guard let snapshot = player.snapshot else { return drawOffline() }

        fillRounded(Layout.nowPlaying, radius: Layout.cardRadius, Colors.card)
        let upNext = NSRect(x: 10, y: Layout.upNextTop, width: 300, height: bounds.height - Layout.margin - Layout.upNextTop)
        fillRounded(upNext, radius: Layout.cardRadius, Colors.card)
        if hovered == .upNext { fillRounded(rect(.upNext), radius: Layout.cardRadius, Colors.hover) }
        let label = NSRect(x: 22, y: Layout.upNextTop + 10, width: 276, height: 16)
        drawText("Up Next", in: label, font: .systemFont(ofSize: 12, weight: .semibold), color: Colors.text)
        let count = snapshot.upNext.count
        drawText(count == 1 ? "1 song" : "\(count) songs", in: label.insetBy(dx: 9, dy: 0).offsetBy(dx: -9, dy: 0),
                 font: .systemFont(ofSize: 12), color: Colors.dim, alignment: .right)
        let chevron = player.upNextCollapsed ? "chevron.right" : "chevron.down"
        if let icon = symbol(chevron, size: 10, color: hovered == .upNext ? Colors.text : Colors.dim) {
            drawSymbol(icon, centeredIn: NSRect(x: label.maxX - 10, y: label.minY, width: 10, height: label.height))
        }
    }

    func drawOffline() {
        fillRounded(Layout.offlineCard, radius: Layout.cardRadius, Colors.card)
        let chip = NSRect(x: 134, y: 34, width: 52, height: 52)
        fillRounded(chip, radius: 12, Colors.chip)
        if let icon = symbol("antenna.radiowaves.left.and.right.slash", size: 20, color: Colors.dim) {
            drawSymbol(icon, centeredIn: chip)
        }
        drawText("ytm-rs isn’t running", in: NSRect(x: 30, y: 100, width: 260, height: 20),
                 font: .systemFont(ofSize: 15, weight: .semibold), color: Colors.text, alignment: .center)
        drawText("Or its remote control is off. In ytm-rs, turn on Settings › Stream Deck.",
                 in: NSRect(x: 30, y: 126, width: 260, height: 34), font: .systemFont(ofSize: 12), color: Colors.dim, alignment: .center, wraps: true)

        let button = Layout.offlineButton
        let accent = NSColor.controlAccentColor
        fillRounded(button, radius: 8, hovered == .open ? accent.blended(withFraction: 0.15, of: .white) ?? accent : accent)
        drawText("Open ytm-rs", in: NSRect(x: button.minX, y: button.minY + 7, width: button.width, height: 17),
                 font: .systemFont(ofSize: 13, weight: .medium), color: .white, alignment: .center)

        let retry = Layout.retryButton
        fillRounded(retry, radius: 8, Colors.chip)
        if hovered == .retry { fillRounded(retry, radius: 8, Colors.hover) }
        drawText("Retry", in: NSRect(x: retry.minX, y: retry.minY + 7, width: retry.width, height: 17),
                 font: .systemFont(ofSize: 13, weight: .medium), color: Colors.text, alignment: .center)
    }

    func link(at event: NSEvent) -> Link? {
        let point = convert(event.locationInWindow, from: nil)
        return [Link.open, .retry, .upNext].first { rect($0).contains(point) }
    }

    override func mouseMoved(with event: NSEvent) {
        let link = link(at: event)
        guard link != hovered else { return }
        hovered = link
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        switch link(at: event) {
        case .open: player.openYTMRS()
        case .retry: player.link.connect()
        case .upNext: player.toggleUpNext()
        case nil: break
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The Now Playing card's contents: cover, title, artist, like, and the controls row.
/// The card itself is drawn by PlayerView; this view and the seek row sit on it.
final class HeaderView: BitmapView {
    enum Button: CaseIterable {
        case like, shuffle, prev, play, next, repeatMode

        // In the card's own coordinates: like beside the title, then the controls row,
        // spread edge to edge as in Control Center.
        var frame: NSRect {
            switch self {
            case .like: NSRect(x: 258, y: 21, width: 30, height: 30)
            case .shuffle: NSRect(x: 18, y: 96, width: 30, height: 30)
            case .prev: NSRect(x: 74, y: 95, width: 32, height: 32)
            case .play: NSRect(x: 132, y: 93, width: 36, height: 36)
            case .next: NSRect(x: 194, y: 95, width: 32, height: 32)
            case .repeatMode: NSRect(x: 252, y: 96, width: 30, height: 30)
            }
        }

        var command: String {
            switch self {
            case .like: "like"
            case .shuffle: "shuffle"
            case .prev: "prev"
            case .play: "toggle"
            case .next: "next"
            case .repeatMode: "repeat"
            }
        }
    }

    unowned let player: Player
    var hovered: Button?
    var pressed: Button?
    /// The cover and title: a click here opens ytm-rs.
    let openArea = NSRect(x: 12, y: 12, width: 240, height: 48)

    init(player: Player) {
        self.player = player
        super.init(frame: Layout.nowPlaying)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let snapshot = player.snapshot else { return }
        // A glow in the cover's colour, strongest at the top of the card, fading out by the controls.
        if let glow = player.coverColor()?.usingColorSpace(.sRGB) {
            let card = NSBezierPath(roundedRect: bounds, xRadius: Layout.cardRadius, yRadius: Layout.cardRadius)
            // Colour shows less on the light card, so it starts stronger there.
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            NSGradient(colors: [glow.withAlphaComponent(dark ? 0.1 : 0.4), glow.withAlphaComponent(0)])?.draw(in: card, angle: 90)
        }
        drawCover(player.covers.image(snapshot.coverURL), in: NSRect(x: 12, y: 12, width: 48, height: 48), radius: 8)
        drawText(snapshot.title, in: NSRect(x: 70, y: 18, width: 182, height: 17), font: .systemFont(ofSize: 13, weight: .semibold), color: Colors.text)
        drawText(snapshot.artist, in: NSRect(x: 70, y: 37, width: 182, height: 16), font: .systemFont(ofSize: 12), color: Colors.dim)
        for button in Button.allCases { draw(button, snapshot) }
    }

    func draw(_ button: Button, _ snapshot: Snapshot) {
        let frame = button.frame
        let accent = player.coverColor() ?? .controlAccentColor
        let on = switch button {
        case .shuffle: snapshot.shuffle
        case .repeatMode: snapshot.repeatMode != "off"
        default: false
        }
        let (name, size, color): (String, CGFloat, NSColor) = switch button {
        case .like: snapshot.liked ? ("heart.fill", 15, .systemPink) : ("heart", 15, Colors.dim)
        case .shuffle: ("shuffle", 13, on ? accent : Colors.dim)
        case .prev: ("backward.fill", 20, Colors.text)
        case .play: (snapshot.playing ? "pause.fill" : "play.fill", 26, Colors.text)
        case .next: ("forward.fill", 20, Colors.text)
        case .repeatMode: (snapshot.repeatMode == "one" ? "repeat.1" : "repeat", 13, on ? accent : Colors.dim)
        }
        if on {
            accent.withAlphaComponent(0.2).setFill()
            NSBezierPath(ovalIn: frame).fill()
        } else if button == hovered {
            Colors.hover.setFill()
            NSBezierPath(ovalIn: frame).fill()
        }
        guard let image = symbol(name, size: size, color: color) else { return }
        drawSymbol(image, centeredIn: frame, fraction: button == pressed ? 0.6 : 1)
    }

    func button(at event: NSEvent) -> Button? {
        let point = convert(event.locationInWindow, from: nil)
        return Button.allCases.first { $0.frame.contains(point) }
    }

    func setHovered(_ button: Button?) {
        guard button != hovered else { return }
        hovered = button
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) { setHovered(button(at: event)) }
    override func mouseExited(with event: NSEvent) { setHovered(nil) }

    override func mouseDown(with event: NSEvent) {
        pressed = button(at: event)
        needsDisplay = true
    }

    override func resetCursorRects() { addCursorRect(openArea, cursor: .pointingHand) }

    override func mouseUp(with event: NSEvent) {
        guard let pressed else {
            if openArea.contains(convert(event.locationInWindow, from: nil)) { player.openYTMRS() }
            return
        }
        self.pressed = nil
        needsDisplay = true
        if button(at: event) == pressed { player.send(command(pressed.command)) }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Elapsed time, the seek bar, time left. The only part that changes every second.
final class SeekView: BitmapView {
    unowned let player: Player
    var hovering = false
    /// Where a drag on the bar is, 0...1, until the mouse is let go.
    var dragFraction: Double?
    var barRect = NSRect.zero
    let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)

    init(player: Player) {
        self.player = player
        super.init(frame: Layout.seek)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let snapshot = player.snapshot else { return }
        let duration = snapshot.duration
        let elapsed = dragFraction.map { Int($0 * Double(duration)) } ?? player.shownPosition()
        let left = clock(elapsed)
        let right = "-" + clock(max(0, duration - elapsed))
        let leftWidth = textWidth(left, font: font)
        let rightWidth = textWidth(right, font: font)
        let textY = bounds.midY - 6.5
        drawText(left, in: NSRect(x: 12, y: textY, width: leftWidth + 2, height: 13), font: font, color: Colors.dim)
        drawText(right, in: NSRect(x: bounds.width - 12 - rightWidth - 2, y: textY, width: rightWidth + 2, height: 13), font: font, color: Colors.dim, alignment: .right)

        // The whole row's height is the target around a 5 pt bar that thickens and shows a knob on hover.
        barRect = NSRect(x: 20 + leftWidth, y: 0, width: bounds.width - 40 - leftWidth - rightWidth, height: bounds.height)
        let active = hovering || dragFraction != nil
        let thickness: CGFloat = active ? 7 : 5
        let line = NSRect(x: barRect.minX, y: barRect.midY - thickness / 2, width: barRect.width, height: thickness)
        fillRounded(line, radius: thickness / 2, Colors.track)
        let done = duration > 0 ? min(1, Double(elapsed) / Double(duration)) : 0
        var filled = line
        filled.size.width = max(thickness, line.width * done)
        fillRounded(filled, radius: thickness / 2, player.coverColor() ?? Colors.text)
        if active {
            let knob = NSRect(x: line.minX + line.width * done - 7, y: line.midY - 7, width: 14, height: 14)
            // White with a soft shadow, so it shows on the light card too.
            let shadow = NSShadow()
            shadow.shadowColor = .black.withAlphaComponent(0.35)
            shadow.shadowBlurRadius = 3
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            NSGraphicsContext.saveGraphicsState()
            shadow.set()
            fillRounded(knob, radius: 7, .white)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// The bar plus some slack past each end, so a grab just off the end still counts.
    func grabbable(_ event: NSEvent) -> Bool {
        barRect.insetBy(dx: -10, dy: 0).contains(convert(event.locationInWindow, from: nil))
    }

    func fraction(at event: NSEvent) -> Double {
        let x = convert(event.locationInWindow, from: nil).x
        return min(1, max(0, (x - barRect.minX) / barRect.width))
    }

    override func mouseMoved(with event: NSEvent) {
        let over = grabbable(event)
        if over != hovering {
            hovering = over
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard (player.snapshot?.duration ?? 0) > 0, grabbable(event) else { return }
        dragFraction = fraction(at: event)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragFraction != nil else { return }
        dragFraction = fraction(at: event)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let dragFraction, let duration = player.snapshot?.duration else { return }
        self.dragFraction = nil
        player.seek(to: dragFraction * Double(duration))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Up next. A table, so only the dozen visible rows exist as views.
final class QueueTable: NSTableView, NSTableViewDataSource, NSTableViewDelegate {
    unowned let player: Player
    var hoveredRow = -1
    static let rowIdentifier = NSUserInterfaceItemIdentifier("row")

    init(player: Player) {
        self.player = player
        super.init(frame: .zero)
        let column = NSTableColumn(identifier: Self.rowIdentifier)
        addTableColumn(column)
        headerView = nil
        style = .plain
        rowHeight = Layout.rowHeight
        intercellSpacing = .zero
        backgroundColor = .clear
        selectionHighlightStyle = .none
        focusRingType = .none
        columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        dataSource = self
        delegate = self
        target = self
        action = #selector(rowClicked)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    func numberOfRows(in tableView: NSTableView) -> Int { player.snapshot?.upNext.count ?? 0 }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let view = makeView(withIdentifier: Self.rowIdentifier, owner: nil) as? QueueRowView ?? QueueRowView(player: player)
        view.item = player.snapshot?.upNext[row]
        view.hovered = row == hoveredRow
        view.needsDisplay = true
        return view
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    @objc func rowClicked() { player.jump(row: clickedRow) }

    func rowView(_ row: Int) -> QueueRowView? {
        guard row >= 0, row < numberOfRows else { return nil }
        return view(atColumn: 0, row: row, makeIfNecessary: false) as? QueueRowView
    }

    /// Hover follows the mouse, and the list scrolling under a still mouse.
    func refreshHover() {
        guard let window else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        setHoveredRow(visibleRect.contains(point) ? row(at: point) : -1)
    }

    func setHoveredRow(_ row: Int) {
        guard row != hoveredRow else { return }
        rowView(hoveredRow)?.hovered = false
        rowView(row)?.hovered = true
        hoveredRow = row
    }

    override func mouseMoved(with event: NSEvent) { refreshHover() }
    override func mouseExited(with event: NSEvent) { setHoveredRow(-1) }
}

final class QueueClipView: NSClipView {
    override func scroll(to newOrigin: NSPoint) {
        super.scroll(to: newOrigin)
        (documentView as? QueueTable)?.refreshHover()
    }
}

final class QueueRowView: BitmapView {
    unowned let player: Player
    var item: QueueItem?
    var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }

    init(player: Player) {
        self.player = player
        super.init(frame: .zero)
        identifier = QueueTable.rowIdentifier
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let item else { return }
        if hovered { fillRounded(bounds, radius: 8, Colors.hover) }
        drawCover(player.covers.image(item.coverURL), in: NSRect(x: 8, y: 6, width: 30, height: 30), radius: 5)
        let width = bounds.width - 56
        drawText(item.title, in: NSRect(x: 48, y: 5, width: width, height: 16), font: .systemFont(ofSize: 12), color: Colors.text)
        drawText(item.artist, in: NSRect(x: 48, y: 21, width: width, height: 15), font: .systemFont(ofSize: 11), color: Colors.dim)
    }
}
