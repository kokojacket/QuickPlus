import Cocoa

extension Controller {
  func updateOpenButton(_ url: URL) {
    let app =
      NSWorkspace.shared.urlForApplication(toOpen: url)?.deletingPathExtension().lastPathComponent
      ?? ""
    openButton.title = String(format: tr("openWith"), app)
    openButton.isHidden = app.isEmpty
  }

  func show(_ url: URL) {
    let previousFrame = window.isVisible ? image.image : nil
    stop()
    presentedFrame = false
    playbackError = nil
    file = url
    window.title = url.lastPathComponent
    titleLabel.stringValue = url.lastPathComponent
    // Allow for the animation completion callback, render tick and audio
    // startup. Total visible hold at full size is about 0.21 s at 30 fps.
    firstFrameDelay =
      directSwitch || window.isVisible || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      ? 0 : 0.105
    guard let p = playerCreate(0, 1) else {
      playbackError = "start"
      window.title = tr("start")
      fit(1.5)
      return
    }
    player = p
    waitingForStart = true
    adjust()
    guard playFile(p, url.path) >= 0 else {
      playbackError = "openError"
      window.title = tr("openError")
      stop()
      fit(1.5)
      return
    }
    image.image = previousFrame
    updateOpenButton(url)
    rotation = 0
    paused = false
    rate = 1
    lower.alphaValue = 0
    upper.alphaValue = 0
    arrange()
    seek.doubleValue = 0
    pause.image = symbol("pause", 16)
    time.stringValue = "00:00"
    needsFit = true
    force = true
    tick = 0
    let t = Timer(timeInterval: 1 / 60, repeats: true) { _ in self.draw() }
    timer = t
    RunLoop.main.add(t, forMode: .common)
  }
  func draw() {
    guard let p = player else { return }
    if failed(p) != 0 {
      playbackError = "playError"
      window.title = tr("playError")
      stop()
      fit(1.5)
      return
    }
    tick += 1
    if needsFit {
      let width = number(p, "dwidth")
      let height = number(p, "dheight")
      if width > 0 && height > 0 {
        needsFit = false
        fit(width / height)
      } else if tick == 35 {
        fit(1.5)
      } else if tick < 35 {
        drainFrame(p)
        return
      }
    }
    if animating && image.image != nil {
      drainFrame(p)
      return
    }
    if waitingForStart && !animating && presentedFrame && !closing {
      let now = CACurrentMediaTime()
      if resumeAt == nil { resumeAt = now + firstFrameDelay }
      if let deadline = resumeAt, now >= deadline {
        waitingForStart = false
        resumeAt = nil
        if setPaused(p, 0) < 0 {
          paused = true
          pause.image = symbol("play", 16)
        }
      }
    }
    if tick % 6 == 0 {
      let pos = number(p, "time-pos")
      seek.maxValue = max(1, number(p, "duration"))
      if !seek.cell!.isHighlighted { seek.doubleValue = pos }
      duration.stringValue = clock(seek.maxValue)
      time.stringValue = clock(pos)
      if number(p, "eof-reached") > 0 {
        if !paused {
          paused = true
          pause.image = symbol("play", 16)
        }
      }
    }
    let size = image.bounds.size
    guard size.width > 1 && size.height > 1 else { return }
    let scale = min(window.backingScaleFactor, 1920 / size.width, 1440 / size.height)
    let w = max(16, Int(size.width * scale))
    let h = max(2, Int(size.height * scale))
    guard ready(p, force ? 1 : 0) != 0 else { return }
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 3,
        hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: ((w + 15) / 16) * 64, bitsPerPixel: 32),
      let data = bitmap.bitmapData, frame(p, Int32(w), Int32(h), data, 1) != 0
    else { return }
    force = false
    let result = NSImage(size: size)
    result.addRepresentation(bitmap)
    image.image = result
    presentedFrame = true
    if awaitingFrame {
      awaitingFrame = false
      zoom(opening: true)
    }
  }
}
