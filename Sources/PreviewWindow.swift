import Cocoa

extension Controller {
  func clearOverlay() {
    overlay?.orderOut(nil)
    overlay = nil
  }

  // Scale one composited frame. Keep playback controls at their final layout throughout.
  func zoom(opening: Bool) {
    clearOverlay()
    let rect = window.frame
    let point = origin ?? CGPoint(x: rect.midX, y: rect.midY)
    let stage = NSWindow(
      contentRect: rect.union(NSRect(origin: point, size: NSSize(width: 1, height: 1))).insetBy(
        dx: -32, dy: -32),
      styleMask: .borderless, backing: .buffered, defer: false)
    stage.isOpaque = false
    stage.backgroundColor = .clear
    stage.ignoresMouseEvents = true
    stage.hasShadow = false
    stage.animationBehavior = .none
    stage.isReleasedWhenClosed = false
    let host = CALayer()
    stage.contentView!.layer = host
    stage.contentView!.wantsLayer = true
    let card = CALayer()
    card.bounds = CGRect(origin: .zero, size: rect.size)
    card.backgroundColor = root.layer?.backgroundColor
    card.cornerRadius = 19
    card.masksToBounds = true
    let picture = CALayer()
    picture.frame = image.convert(image.bounds, to: nil)
    picture.cornerRadius = 14
    picture.masksToBounds = true
    picture.contentsGravity = .resizeAspect
    picture.contents = image.image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    picture.backgroundColor = NSColor.black.cgColor
    card.addSublayer(picture)
    if let bitmap = header.bitmapImageRepForCachingDisplay(in: header.bounds) {
      header.cacheDisplay(in: header.bounds, to: bitmap)
      let bar = CALayer()
      bar.frame = header.frame
      bar.contents = bitmap.cgImage
      card.addSublayer(bar)
    }
    let full = CGPoint(x: rect.midX - stage.frame.minX, y: rect.midY - stage.frame.minY)
    let small = CGPoint(x: point.x - stage.frame.minX, y: point.y - stage.frame.minY)
    let start = opening ? small : full
    let end = opening ? full : small
    let scale = 7 / rect.width
    let duration = opening ? 0.34 : 0.20
    let curve =
      opening
      ? CAMediaTimingFunction(controlPoints: 0.13, 0.76, 0.19, 1)
      : CAMediaTimingFunction(controlPoints: 0.42, 0, 0.58, 1)
    let id = transition
    animating = true
    overlay = stage
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    host.addSublayer(card)
    card.position = end
    card.transform = CATransform3DMakeScale(opening ? 1 : scale, opening ? 1 : scale, 1)
    card.opacity = opening ? 1 : 0
    let move = CABasicAnimation(keyPath: "position")
    move.fromValue = NSValue(point: start)
    move.toValue = NSValue(point: end)
    let grow = CABasicAnimation(keyPath: "transform.scale")
    grow.fromValue = opening ? scale : 1
    grow.toValue = opening ? 1 : scale
    for animation in [move, grow] {
      animation.duration = duration
      animation.timingFunction = curve
    }
    let fade = CAKeyframeAnimation(keyPath: "opacity")
    fade.values = opening ? [0, 1, 1] : [1, 1, 0]
    fade.keyTimes = opening ? [0, 0.16, 1] : [0, 0.52, 1]
    fade.duration = duration
    let group = CAAnimationGroup()
    group.animations = [move, grow, fade]
    group.duration = duration
    CATransaction.setCompletionBlock { [weak self] in
      guard let self, self.transition == id else { return }
      self.animating = false
      if opening {
        self.window.alphaValue = 1
        self.force = true
      } else {
        self.window.close()
      }
      self.clearOverlay()
    }
    card.add(group, forKey: "zoom")
    stage.order(.above, relativeTo: window.windowNumber)
    window.alphaValue = 0
    CATransaction.commit()
  }
  func dismiss() {
    guard !closing else { return }
    closing = true
    timer?.invalidate()
    if let p = player { change(p, "volume", 0) }
    guard !window.styleMask.contains(.fullScreen),
      !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    else {
      window.close()
      return
    }
    transition += 1
    if window.isVisible && image.image != nil && overlay == nil {
      zoom(opening: false)
    } else {
      window.close()
    }
  }
  func windowWillClose(_ notification: Notification) {
    transition += 1
    animating = false
    closing = false
    let target = finder
    clearOverlay()
    awaitingFrame = false
    origin = nil
    endFollowing()
    directSwitch = false
    if let target, !target.isTerminated, NSApp.isActive {
      NSApp.yieldActivation(to: target)
      target.activate(options: [])
    }
    stop()
    file = nil
  }
  func fit(_ aspect: CGFloat) {
    guard
      let screen = NSScreen.screens.first(where: {
        $0.frame.contains(origin ?? window.frame.origin)
      }) ?? window.screen ?? NSScreen.main
    else { return }
    let visible = screen.visibleFrame
    let chrome: CGFloat = 44
    let height = min(round(visible.height * 0.936) - chrome, (visible.width * 0.94 - 12) / aspect)
    let compact = audioOnly || playbackError != nil
    let size = compact
      ? NSSize(width: min(678, visible.width * 0.94), height: min(330, visible.height * 0.9))
      : NSSize(width: max(398, floor(height * aspect / 2) * 2 + 12), height: round(height) + chrome)
    let target = NSRect(
      x: round(visible.midX - size.width / 2), y: ceil(visible.midY - size.height / 2),
      width: size.width, height: size.height)
    if awaitingFrame || overlay != nil {
      clearOverlay()
      awaitingFrame = false
      window.alphaValue = 1
    }
    let opening = !window.isVisible
    let motion =
      opening && !compact && !directSwitch && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      && !window.styleMask.contains(.fullScreen)
    directSwitch = false
    transition += 1
    animating = motion
    if opening {
      window.alphaValue = motion ? 0 : 1
      window.setFrame(target, display: false)
      arrange()
      window.contentView?.layoutSubtreeIfNeeded()
      presentWindow(window)
      if motion && player != nil {
        awaitingFrame = true
      } else {
        animating = false
        window.alphaValue = 1
      }
      return
    }
    if !isFull {
      window.setFrame(target, display: true)
      arrange()
    }
    window.alphaValue = 1
  }
  func windowDidExitFullScreen(_ notification: Notification) {
    arrange()
    force = true
  }
  func windowDidEnterFullScreen(_ notification: Notification) {
    arrange()
    force = true
  }
  func windowDidResize(_ notification: Notification) {
    arrange()
    force = true
  }
}
