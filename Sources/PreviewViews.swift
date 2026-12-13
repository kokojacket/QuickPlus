import Cocoa

func symbol(_ name: String, _ size: CGFloat = 18) -> NSImage? {
  guard let url = Bundle.main.resourceURL?.appendingPathComponent("Icons/\(name).svg"),
    var svg = try? String(contentsOf: url, encoding: .utf8)
  else { return nil }
  svg = svg.replacingOccurrences(of: "currentColor", with: "black")
  if ["pause", "play", "volume-2"].contains(name) {
    svg = svg.replacingOccurrences(of: "fill=\"none\"", with: "fill=\"black\"")
  }
  let result = NSImage(data: Data(svg.utf8))
  result?.size = NSSize(width: size, height: size)
  result?.isTemplate = true
  return result
}
final class Surface: NSView {
  var area: NSTrackingArea?
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let area { removeTrackingArea(area) }
    let tracking = NSTrackingArea(
      rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseMoved, .mouseEnteredAndExited],
      owner: self)
    addTrackingArea(tracking)
    area = tracking
  }
  override func mouseMoved(with event: NSEvent) { controller.reveal() }
  override func mouseExited(with event: NSEvent) { controller.scheduleHide(0.3) }
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 {
      controller.full()
    } else if event.locationInWindow.y >= bounds.height - 38 {
      window?.performDrag(with: event)
    } else {
      controller.toggle()
    }
  }
  override func layout() {
    super.layout()
    controller.arrange()
  }
}
final class VideoImage: NSImageView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
final class Track: NSSlider {
  var onBegin: (() -> Void)?
  var onEnd: (() -> Void)?
  private(set) var isTrackingMouse = false
  override func mouseDown(with event: NSEvent) {
    isTrackingMouse = true
    onBegin?()
    defer {
      isTrackingMouse = false
      onEnd?()
    }
    super.mouseDown(with: event)
  }

  override func draw(_ dirtyRect: NSRect) {
    let fraction = CGFloat((doubleValue - minValue) / max(0.01, maxValue - minValue))
    let rail = NSRect(x: 2, y: bounds.midY - 3, width: bounds.width - 4, height: 6)
    let path = NSBezierPath(roundedRect: rail, xRadius: 3, yRadius: 3)
    NSColor.white.withAlphaComponent(0.12).setFill()
    path.fill()
    NSColor.white.withAlphaComponent(0.27).setStroke()
    path.lineWidth = 0.7
    path.stroke()
    let x = 9 + fraction * (bounds.width - 18)
    NSColor.white.setFill()
    NSBezierPath(
      roundedRect: NSRect(x: 2, y: rail.minY, width: x - 2, height: 6), xRadius: 3, yRadius: 3
    ).fill()
    NSColor(white: 0.89, alpha: 1).setFill()
    let thumb = NSBezierPath(
      roundedRect: NSRect(x: x - 9, y: bounds.midY - 7.5, width: 18, height: 15), xRadius: 7.5,
      yRadius: 7.5)
    thumb.fill()
    NSColor.white.setStroke()
    thumb.stroke()
  }
}

final class PreviewWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      event.charactersIgnoringModifiers == ","
    {
      controller.showSettings()
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 49, 53: if !event.isARepeat { controller.dismiss() }
    case 123...126: controller.arrow(event)
    default: super.keyDown(with: event)
    }
  }
}

// Throttle coarse seeks during the drag. Never drop the final exact seek,
// even when the most recent value was already sent as a keyframe preview.
struct ScrubState {
  private(set) var active = false
  private var latest: Double?
  private var pending = false
  private var nextPreview: TimeInterval = 0

  mutating func begin() {
    self = ScrubState()
    active = true
  }
  mutating func update(_ position: Double) {
    guard active else { return }
    latest = position
    pending = true
  }
  mutating func preview(at now: TimeInterval) -> Double? {
    guard active, pending, now >= nextPreview else { return nil }
    pending = false
    nextPreview = now + 0.08
    return latest
  }
  mutating func end() -> Double? {
    let target = latest
    self = ScrubState()
    return target
  }
}

// The audio surface never waits for a video frame. Its own views ignore
// mouse hits, so clicking the card still controls playback just like video.
final class PlaybackCard: NSView {
  private let glyph = NSImageView()
  private let name = NSTextField(labelWithString: "")
  private let detail = NSTextField(labelWithString: "")
  override init(frame: NSRect) {
    super.init(frame: frame)
    isHidden = true
    addSubview(glyph)
    name.font = .systemFont(ofSize: 19, weight: .semibold)
    detail.font = .systemFont(ofSize: 13, weight: .medium)
    name.textColor = .white
    detail.textColor = .white.withAlphaComponent(0.72)
    for text in [name, detail] {
      text.alignment = .center
      text.maximumNumberOfLines = 1
      text.lineBreakMode = .byTruncatingMiddle
      addSubview(text)
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func layout() {
    super.layout()
    let center = bounds.midY
    let width = max(20, bounds.width - 52)
    let iconHeight: CGFloat = bounds.height < 220 ? 0 : 50
    glyph.frame = NSRect(x: bounds.midX - 28, y: center + 4, width: 56, height: iconHeight)
    let top = center - (iconHeight > 0 ? 31 : 5)
    name.frame = NSRect(x: 26, y: top, width: width, height: 25)
    detail.frame = NSRect(x: 26, y: top - 24, width: width, height: 20)
  }
  func present(title: String, subtitle: String, error: Bool = false) {
    let icon = error ? "exclamationmark.triangle" : "waveform"
    glyph.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 39, weight: .medium))
    glyph.contentTintColor = error ? .systemOrange : .systemTeal
    name.stringValue = title
    detail.stringValue = subtitle
    name.toolTip = title
    detail.toolTip = subtitle
    isHidden = false
  }
}
