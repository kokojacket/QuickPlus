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
