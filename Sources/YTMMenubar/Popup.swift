// The popup's views. Plain AppKit views that draw themselves, so a snapshot redraws
// only the part that changed: the seek row once a second, the header on a new song,
// the list when the queue changes.

import AppKit

func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

// Zenwritten Dark, with a few quiet greys between its background and text.
enum Colors {
    static let background = rgb(0x191919)
    static let hover = rgb(0x232323)
    static let track = rgb(0x2b2b2b)
    static let line = rgb(0x242424)
    static let text = rgb(0xbbbbbb)
    static let bright = rgb(0xe4e4e4)
    static let dim = rgb(0x7c7c7c)
    static let blue = rgb(0x6099c0)
}

enum Layout {
    static let width: CGFloat = 360
    static let height: CGFloat = 620
    static let headerHeight: CGFloat = 112
    static let seekHeight: CGFloat = 42
    static let dividerY: CGFloat = 154
    static let listTop: CGFloat = 195
    static let footerHeight: CGFloat = 40
    static let rowHeight: CGFloat = 56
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

/// An SF Symbol in one colour, kept: the popup only ever uses a dozen of them.
func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImage? {
    let key = "\(name) \(size) \(color)"
    if let image = symbolCache[key] { return image }
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    symbolCache[key] = image
    return image
}

/// A view that draws on the CPU into a bitmap and hands that to its layer. A plain
/// `draw(_:)` view, once redrawn, makes AppKit draw layers on the GPU, which costs
/// ~120 MB of graphics memory for as long as redraws keep coming (measured on macOS 27,
/// also in a 30-line test app). Subclasses still just override `draw(_:)`.
class BitmapView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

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
        draw(bounds)
        NSGraphicsContext.restoreGraphicsState()
        layer.contents = context.makeImage()
        layer.contentsScale = scale
    }
}

final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The whole popup: background, divider, "Up next" heading, Quit, and the three live parts.
final class PlayerView: BitmapView {
    unowned let player: Player
    let header: HeaderView
    let seek: SeekView
    let table: QueueTable
    let scroll = NSScrollView()
    let quitRect = NSRect(x: Layout.width - 60, y: Layout.height - Layout.footerHeight, width: 60, height: Layout.footerHeight)
    var quitHovered = false

    init(player: Player) {
        self.player = player
        header = HeaderView(player: player)
        seek = SeekView(player: player)
        table = QueueTable(player: player)
        super.init(frame: NSRect(x: 0, y: 0, width: Layout.width, height: Layout.height))

        seek.frame.origin.y = Layout.headerHeight
        let listHeight = Layout.height - Layout.listTop - Layout.footerHeight
        scroll.frame = NSRect(x: 12, y: Layout.listTop, width: Layout.width - 24, height: listHeight)
        scroll.contentView = QueueClipView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.backgroundColor = Colors.background
        table.tableColumns[0].width = scroll.contentSize.width
        for view in [header, seek, scroll] { addSubview(view) }
        addTrackingArea(NSTrackingArea(rect: quitRect, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
        showConnected()
    }

    required init?(coder: NSCoder) { fatalError() }

    func showConnected() {
        let connected = player.snapshot != nil
        for view in [header, seek, scroll] { view.isHidden = !connected }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        Colors.background.setFill()
        dirtyRect.fill()
        let small = NSFont.systemFont(ofSize: 12)
        drawText("Quit", in: NSRect(x: 0, y: Layout.height - 27, width: Layout.width - 20, height: 16),
                 font: small, color: quitHovered ? Colors.text : Colors.dim, alignment: .right)
        guard let snapshot = player.snapshot else {
            drawText("ytm-rs isn't running", in: NSRect(x: 24, y: 24, width: 312, height: 22), font: .systemFont(ofSize: 16), color: Colors.bright)
            drawText("Or its remote control is off: turn on Settings › Stream Deck in ytm-rs.",
                     in: NSRect(x: 24, y: 52, width: 312, height: 40), font: .systemFont(ofSize: 13), color: Colors.dim, wraps: true)
            return
        }
        Colors.line.setFill()
        NSRect(x: 20, y: Layout.dividerY, width: Layout.width - 40, height: 1).fill()
        let label = NSRect(x: 20, y: Layout.dividerY + 17, width: Layout.width - 40, height: 16)
        drawText("Up next", in: label, font: .systemFont(ofSize: 12, weight: .medium), color: Colors.dim)
        drawText("\(snapshot.upNext.count)", in: label, font: small, color: Colors.dim, alignment: .right)
    }

    override func resetCursorRects() {
        addCursorRect(quitRect, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) { setQuitHovered(true) }
    override func mouseExited(with event: NSEvent) { setQuitHovered(false) }

    func setQuitHovered(_ hovered: Bool) {
        quitHovered = hovered
        setNeedsDisplay(quitRect)
    }

    override func mouseUp(with event: NSEvent) {
        if quitRect.contains(convert(event.locationInWindow, from: nil)) { NSApp.terminate(nil) }
    }
}

/// Controls row, then the song: cover, title, artist.
final class HeaderView: BitmapView {
    enum Button: CaseIterable {
        case shuffle, prev, play, next, repeatMode

        // Centred in the row with 10 pt gaps: 30, 38, 44, 38, 30 wide.
        var frame: NSRect {
            switch self {
            case .shuffle: NSRect(x: 70, y: 21, width: 30, height: 30)
            case .prev: NSRect(x: 110, y: 17, width: 38, height: 38)
            case .play: NSRect(x: 158, y: 14, width: 44, height: 44)
            case .next: NSRect(x: 212, y: 17, width: 38, height: 38)
            case .repeatMode: NSRect(x: 260, y: 21, width: 30, height: 30)
            }
        }

        var command: String {
            switch self {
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

    init(player: Player) {
        self.player = player
        super.init(frame: NSRect(x: 0, y: 0, width: Layout.width, height: Layout.headerHeight))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let snapshot = player.snapshot else { return }
        Colors.background.setFill()
        dirtyRect.fill()
        for button in Button.allCases { draw(button, snapshot) }

        let cover = NSRect(x: 20, y: 72, width: 40, height: 40)
        drawCover(player.covers.image(snapshot.coverURL), in: cover, radius: 8)
        drawText(snapshot.title, in: NSRect(x: 70, y: 75, width: 270, height: 18), font: .systemFont(ofSize: 14, weight: .semibold), color: Colors.bright)
        drawText(snapshot.artist, in: NSRect(x: 70, y: 94, width: 270, height: 16), font: .systemFont(ofSize: 12), color: Colors.dim)
    }

    func draw(_ button: Button, _ snapshot: Snapshot) {
        let frame = button.frame
        let circle = NSBezierPath(ovalIn: frame)
        let active = button == hovered
        let modeColor = { (on: Bool) in on ? Colors.blue : Colors.dim }
        let (name, size, color): (String, CGFloat, NSColor) = switch button {
        case .shuffle: ("shuffle", 13, modeColor(snapshot.shuffle))
        case .prev: ("backward.end.fill", 16, Colors.bright)
        case .play: (snapshot.playing ? "pause.fill" : "play.fill", 18, Colors.background)
        case .next: ("forward.end.fill", 16, Colors.bright)
        case .repeatMode: (snapshot.repeatMode == "one" ? "repeat.1" : "repeat", 13, modeColor(snapshot.repeatMode != "off"))
        }
        if button == .play {
            (active ? NSColor.white : Colors.bright).setFill()
            circle.fill()
        } else if active {
            Colors.hover.setFill()
            circle.fill()
        }
        guard let image = symbol(name, size: size, color: color) else { return }
        let origin = NSPoint(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2)
        image.draw(in: NSRect(origin: origin, size: image.size), from: .zero, operation: .sourceOver,
                   fraction: button == pressed ? 0.7 : 1, respectFlipped: true, hints: nil)
    }

    func button(at event: NSEvent) -> Button? {
        let point = convert(event.locationInWindow, from: nil)
        return Button.allCases.first { $0.frame.contains(point) }
    }

    func setHovered(_ button: Button?) {
        guard button != hovered else { return }
        for changed in [hovered, button].compactMap({ $0 }) { setNeedsDisplay(changed.frame) }
        hovered = button
    }

    override func mouseMoved(with event: NSEvent) { setHovered(button(at: event)) }
    override func mouseExited(with event: NSEvent) { setHovered(nil) }

    override func mouseDown(with event: NSEvent) {
        pressed = button(at: event)
        if let pressed { setNeedsDisplay(pressed.frame) }
    }

    override func mouseUp(with event: NSEvent) {
        guard let pressed else { return }
        self.pressed = nil
        setNeedsDisplay(pressed.frame)
        if button(at: event) == pressed { player.send(command(pressed.command)) }
    }

    override func resetCursorRects() {
        for button in Button.allCases { addCursorRect(button.frame, cursor: .pointingHand) }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Elapsed time, the seek bar, total time. The only part that changes every second.
final class SeekView: BitmapView {
    unowned let player: Player
    var hovering = false
    /// Where a drag on the bar is, 0...1, until the mouse is let go.
    var dragFraction: Double?
    var barRect = NSRect.zero
    let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)

    init(player: Player) {
        self.player = player
        super.init(frame: NSRect(x: 0, y: 0, width: Layout.width, height: Layout.seekHeight))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let snapshot = player.snapshot else { return }
        Colors.background.setFill()
        dirtyRect.fill()
        let duration = snapshot.duration
        let elapsed = dragFraction.map { Int($0 * Double(duration)) } ?? player.shownPosition()
        let left = clock(elapsed)
        let right = clock(duration)
        let leftWidth = textWidth(left, font: font)
        let rightWidth = textWidth(right, font: font)
        drawText(left, in: NSRect(x: 20, y: 12, width: leftWidth + 2, height: 16), font: font, color: Colors.dim)
        drawText(right, in: NSRect(x: Layout.width - 20 - rightWidth - 2, y: 12, width: rightWidth + 2, height: 16), font: font, color: Colors.dim, alignment: .right)

        // A 16 pt tall target around a 3 pt line that thickens on hover.
        barRect = NSRect(x: 30 + leftWidth, y: 12, width: Layout.width - 60 - leftWidth - rightWidth, height: 16)
        let thickness: CGFloat = hovering || dragFraction != nil ? 5 : 3
        let line = NSRect(x: barRect.minX, y: barRect.midY - thickness / 2, width: barRect.width, height: thickness)
        Colors.track.setFill()
        NSBezierPath(roundedRect: line, xRadius: thickness / 2, yRadius: thickness / 2).fill()
        let done = duration > 0 ? min(1, Double(elapsed) / Double(duration)) : 0
        var filled = line
        filled.size.width = line.width * done
        Colors.text.setFill()
        NSBezierPath(roundedRect: filled, xRadius: thickness / 2, yRadius: thickness / 2).fill()
    }

    func fraction(at event: NSEvent) -> Double {
        let x = convert(event.locationInWindow, from: nil).x
        return min(1, max(0, (x - barRect.minX) / barRect.width))
    }

    override func mouseMoved(with event: NSEvent) {
        let over = barRect.contains(convert(event.locationInWindow, from: nil))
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
        guard (player.snapshot?.duration ?? 0) > 0, barRect.contains(convert(event.locationInWindow, from: nil)) else { return }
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

    override func resetCursorRects() { addCursorRect(barRect, cursor: .pointingHand) }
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
        backgroundColor = Colors.background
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
        Colors.background.setFill()
        bounds.fill()
        guard let item else { return }
        if hovered {
            Colors.hover.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        }
        drawCover(player.covers.image(item.coverURL), in: NSRect(x: 8, y: 8, width: 40, height: 40), radius: 6)
        let width = bounds.width - 68
        drawText(item.title, in: NSRect(x: 60, y: 10, width: width, height: 18), font: .systemFont(ofSize: 14), color: Colors.text)
        drawText(item.artist, in: NSRect(x: 60, y: 30, width: width, height: 16), font: .systemFont(ofSize: 12), color: Colors.dim)
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}
