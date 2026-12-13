import Cocoa

extension Controller {
  func updateOpenButton(_ url: URL) {
    let app =
      NSWorkspace.shared.urlForApplication(toOpen: url)?.deletingPathExtension().lastPathComponent
      ?? ""
    openButton.title = String(format: tr("openWith"), app)
    openButton.isHidden = app.isEmpty
  }

  // Finder passes its routing decision; choosing a file explicitly uses
  // QuickPlus regardless of native support. Never load a prepared file twice.
  func show(_ url: URL, route: PreviewRoute? = nil, silent: Bool = false) {
    if case .native? = route { return }
    let previousFrame = window.isVisible ? image.image : nil
    stop()
    transition &+= 1
    clearOverlay()
    awaitingFrame = false
    animating = false
    closing = false
    presentedFrame = false
    playbackError = nil
    playbackDetail = ""
    file = url
    audioOnly = Audio().accepts(url)
    window.title = url.lastPathComponent
    titleLabel.stringValue = url.lastPathComponent
    updateOpenButton(url)
    infoCard.isHidden = true
    lower.isHidden = false
    upper.isHidden = false
    lower.alphaValue = audioOnly ? 1 : 0
    upper.alphaValue = audioOnly ? 1 : 0
    if case let .audio(prepared)? = route {
      session = prepared
    } else {
      session = PlaybackSession(audioOnly: audioOnly, silent: silent)
      guard let p = player else { playbackFailed("start"); return }
      let result = playFile(p, url.path)
      guard result >= 0 else { playbackFailed("openError", code: result); return }
    }
    waitingForStart = true
    adjust()
    image.image = audioOnly ? nil : previousFrame
    rotation = 0
    paused = false
    rate = 1
    arrange()
    seek.maxValue = 1
    seek.doubleValue = 0
    seek.isEnabled = false
    pause.image = symbol("pause", 16)
    time.stringValue = "00:00"
    duration.stringValue = "–:––"
    needsFit = !audioOnly
    force = true
    tick = 0
    schedulePlaybackTimer()
    if audioOnly {
      updateAudioCard()
      fit(2)
      draw()
    }
  }

  // A paused or finished video only needs to process input and events.
  // Keep this low-rate timer alive for seeks, resizes and track changes.
  func schedulePlaybackTimer() {
    timer?.invalidate()
    let id = sessionID
    let interval = paused ? 0.1 : (audioOnly ? 0.06 : 1 / 60)
    let t = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
      guard let self, self.sessionID == id else { timer.invalidate(); return }
      self.draw()
    }
    timer = t
    RunLoop.main.add(t, forMode: .common)
  }

  func updateAudioCard() {
    guard let url = file, let p = player else { return }
    let title = String(validatingUTF8: audioTitle(p)) ?? ""
    let artist = String(validatingUTF8: audioArtist(p)) ?? ""
    let sampleRate = number(p, "audio-params/samplerate")
    var parts = [artist, url.pathExtension.uppercased()].filter { !$0.isEmpty }
    if sampleRate > 0 { parts.append(String(format: "%g kHz", sampleRate / 1000)) }
    infoCard.present(
      title: title.isEmpty ? url.deletingPathExtension().lastPathComponent : title,
      subtitle: parts.joined(separator: "  ·  "))
  }

  func playbackFailed(_ key: String, code: Int32 = 0) {
    stop()
    playbackError = key
    playbackDetail = code < 0 ? String(cString: playerErrorString(code)) : ""
    lower.isHidden = true
    upper.isHidden = true
    refreshPlaybackError()
    fit(2)
  }

  func refreshPlaybackError() {
    guard let key = playbackError else { return }
    window.title = tr(key)
    infoCard.present(title: tr(key), subtitle: playbackDetail, error: true)
  }

  func draw() {
    guard let active = session else { return }
    defer { withExtendedLifetime(active) {} }
    let p = active.raw
    let error = failed(p)
    if error != 0 {
      playbackFailed("playError", code: error)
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
    guard session === active, !closing else { return }
    if animating && image.image != nil {
      drainFrame(p)
      return
    }
    // Video and audio have different readiness signals. A sound file may
    // never produce a frame, even when it carries embedded cover art.
    if waitingForStart && !animating && !closing {
      if audioOnly ? audioReady(p) != 0 : presentedFrame {
        waitingForStart = false
        if audioOnly { updateAudioCard() }
        if setPaused(p, 0) < 0 {
          paused = true
          schedulePlaybackTimer()
          pause.image = symbol("play", 16)
        }
      } else if audioOnly && tick > 80 {
        playbackFailed("openError")
        return
      }
    }
    if let target = scrubbing.preview(at: CACurrentMediaTime()) {
      _ = seekTo(p, target, 0)
    }
    if audioOnly || paused || tick % 6 == 0 {
      let pos = number(p, "time-pos")
      let length = number(p, "duration")
      seek.isEnabled = length > 0
      seek.maxValue = length > 0 ? length : 1
      if !scrubbing.active && !seek.isTrackingMouse {
        seek.doubleValue = pos
        time.stringValue = clock(pos)
      }
      duration.stringValue = length > 0 ? clock(length) : "–:––"
      if number(p, "eof-reached") > 0 && !paused {
        paused = true
        schedulePlaybackTimer()
        pause.image = symbol("play", 16)
      }
    }
    guard !audioOnly else { return }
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
