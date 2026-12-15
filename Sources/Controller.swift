import Cocoa

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate {
  var settings: SettingsWindow?
  var finderAccess: FinderAccessState = .unknown
  var playbackError: String?
  var localizedButtons: [(NSButton, String)] = []
  var covers: Covers!
  var status: NSStatusItem!
  var tap: CFMachPort?
  var session: PlaybackSession?
  var player: UnsafeMutableRawPointer? { session?.raw }
  var sessionID = 0
  var scrubbing = ScrubState()
  let infoCard = PlaybackCard()
  var playbackDetail = ""
  var audioOnly = false
  var timer: Timer?
  var file: URL?
  var pending = false
  var finder: NSRunningApplication?
  var needsFit = false
  var closing = false
  var animating = false
  var transition = 0
  var paused = false
  // The playback clock stays stopped while the opening snapshot is on screen.
  var presentedFrame = false
  var waitingForStart = false
  var force = true
  var tick = 0
  var presentWindow: (NSWindow) -> Void = { window in
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  let window = PreviewWindow(
    contentRect: NSRect(x: 0, y: 0, width: 820, height: 550),
    styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered,
    defer: false)
  let image = VideoImage()
  let seek = Track(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
  let volume = Track(value: 100, minValue: 0, maxValue: 100, target: nil, action: nil)
  let pause = NSButton(title: tr("pause"), target: nil, action: nil)
  let time = NSTextField(labelWithString: "00:00")
  var allVideos: Bool {
    get { UserDefaults.standard.bool(forKey: "allVideos") }
    set { UserDefaults.standard.set(newValue, forKey: "allVideos") }
  }
  let root = Surface()
  let titleLabel = NSTextField(labelWithString: "")
  let duration = NSTextField(labelWithString: "00:00")
  let header = NSView()
  let lower = NSVisualEffectView(), upper = NSVisualEffectView()
  let openButton = NSButton()
  let audio = NSButton()
  let speed = NSButton()
  let rotate = NSButton()
  let share = NSButton()
  let clips = NSButton()
  let dismissButton = NSButton(), fullscreen = NSButton()
  var hideTimer: Timer?
  var rotation = 0
  var oldVolume = 100.0
  private var muted = false
  var rate = 1.0
  let back = NSButton(), forward = NSButton()
  let backText = NSTextField(labelWithString: "15"),
    forwardText = NSTextField(labelWithString: "15")
  var isFull: Bool { window.styleMask.contains(.fullScreen) }
  func button(
    _ b: NSButton, _ parent: NSView, _ icon: String, _ action: Selector, _ hintKey: String,
    _ size: CGFloat = 18
  ) {
    b.title = ""
    b.isBordered = false
    b.imagePosition = .imageOnly
    b.image = symbol(icon, size)
    b.refusesFirstResponder = true
    b.contentTintColor = parent === header ? NSColor.labelColor.withAlphaComponent(0.8) : .white
    b.target = self
    b.action = action
    localizedButtons.append((b, hintKey))
    let hint = tr(hintKey)
    b.toolTip = hint
    b.setAccessibilityLabel(hint)
    parent.addSubview(b)
  }
  func configure() {
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      window.standardWindowButton(type)?.isHidden = true
    }
    window.isOpaque = false
    window.backgroundColor = .clear
    window.acceptsMouseMovedEvents = true
    window.minSize = NSSize(width: 398, height: 230)
    window.contentView = root
    root.wantsLayer = true
    root.layer?.masksToBounds = true
    root.layer?.borderWidth = 1
    root.layer?.borderColor = NSColor.white.withAlphaComponent(0.48).cgColor
    root.layer?.cornerCurve = .continuous
    root.addSubview(image)
    image.wantsLayer = true
    image.layer?.masksToBounds = true
    image.layer?.backgroundColor = NSColor.black.cgColor
    image.imageScaling = .scaleProportionallyUpOrDown
    root.addSubview(infoCard)
    root.addSubview(header)
    button(dismissButton, header, "x", #selector(doClose), "close", 12)
    button(fullscreen, header, "maximize-2", #selector(full), "full", 9)
    for item in [dismissButton, fullscreen] {
      item.wantsLayer = true
      item.layer?.backgroundColor = NSColor(white: 0.22, alpha: 1).cgColor
      item.layer?.cornerRadius = 6
      item.contentTintColor = NSColor(white: 0.79, alpha: 1)
    }
    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.textColor = .labelColor.withAlphaComponent(0.82)
    titleLabel.lineBreakMode = .byTruncatingMiddle
    titleLabel.maximumNumberOfLines = 1
    header.addSubview(titleLabel)
    button(clips, header, "film", #selector(loopMenu), "loop", 16)
    button(rotate, header, "rotate-ccw-square", #selector(turn), "rotate", 16)
    button(share, header, "share", #selector(shareFile), "share", 16)
    openButton.target = self
    openButton.action = #selector(openDefault)
    openButton.refusesFirstResponder = true
    openButton.font = .systemFont(ofSize: 12, weight: .regular)
    openButton.isBordered = false
    openButton.wantsLayer = true
    openButton.layer?.cornerRadius = 12
    openButton.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.07).cgColor
    openButton.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.2).cgColor
    openButton.layer?.borderWidth = 1
    header.addSubview(openButton)
    for view in [lower, upper] {
      view.appearance = NSAppearance(named: .darkAqua)
      view.blendingMode = .withinWindow
      view.material = .hudWindow
      view.state = .active
      view.wantsLayer = true
      view.layer?.cornerRadius = 18
      view.layer?.masksToBounds = true
      view.layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
      view.layer?.borderWidth = 0.9
      view.alphaValue = 0
      root.addSubview(view)
    }
    button(pause, lower, "pause", #selector(toggle), "playPause", 16)
    button(back, lower, "rotate-ccw", #selector(jump(_:)), "back", 19)
    button(forward, lower, "rotate-cw", #selector(jump(_:)), "next", 19)
    for (button, label) in [(back, backText), (forward, forwardText)] {
      label.font = .systemFont(ofSize: 8, weight: .medium)
      label.alignment = .center
      label.frame = NSRect(x: 3, y: 7, width: 20, height: 11)
      label.isEnabled = false
      button.addSubview(label)
    }
    button(speed, lower, "gauge", #selector(speedMenu), "speed", 19)
    button(audio, upper, "volume-2", #selector(mute), "mute", 18)
    for label in [time, duration] {
      label.alignment = .center
      label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
      label.textColor = .secondaryLabelColor
      lower.addSubview(label)
    }
    lower.addSubview(seek)
    upper.addSubview(volume)
    for slider in [seek, volume] {
      slider.target = self
      slider.refusesFirstResponder = true
      slider.isContinuous = true
    }
    seek.action = #selector(scrub)
    seek.onBegin = { [weak self] in
      guard let self else { return }
      self.scrubbing.begin()
    }
    seek.onEnd = { [weak self] in self?.finishScrub() }
    volume.action = #selector(adjust)
    arrange()
  }
  func arrange() {
    let w = root.bounds.width
    let h = root.bounds.height
    guard w >= 300 && h > 100 else { return }
    let dark = root.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    root.layer?.backgroundColor =
      isFull ? NSColor.black.cgColor : NSColor(white: dark ? 0.18 : 0.74, alpha: 1).cgColor
    root.layer?.cornerRadius = isFull ? 0 : 19
    root.layer?.borderWidth = isFull ? 0 : 1
    image.frame = isFull ? root.bounds : NSRect(x: 6, y: 6, width: w - 12, height: h - 44)
    image.layer?.cornerRadius = isFull ? 0 : 14
    infoCard.frame = image.frame
    rotate.isHidden = audioOnly || playbackError != nil
    fullscreen.isHidden = audioOnly && !isFull
    clips.isHidden = playbackError != nil
    header.isHidden = isFull
    header.frame = NSRect(x: 0, y: h - 38, width: w, height: 38)
    dismissButton.frame = NSRect(x: 12, y: 13, width: 12, height: 12)
    fullscreen.frame = NSRect(x: 32, y: 13, width: 12, height: 12)
    let width = min(164, max(100, openButton.intrinsicContentSize.width + 18))
    let left = w - 9 - width
    openButton.frame = NSRect(x: left, y: 7, width: width, height: 24)
    share.frame = NSRect(x: left - 36, y: 6, width: 25, height: 26)
    rotate.frame = NSRect(x: left - 76, y: 6, width: 25, height: 26)
    clips.frame = NSRect(x: left - (rotate.isHidden ? 76 : 117), y: 6, width: 26, height: 26)
    let labelStart: CGFloat = fullscreen.isHidden ? 34 : 51
    titleLabel.frame = NSRect(
      x: labelStart, y: 10, width: max(40, clips.frame.minX - labelStart - 7), height: 18)
    let bar = min(748, w - 24)
    let wide = bar >= 625
    back.isHidden = !wide
    forward.isHidden = !wide
    back.frame = NSRect(x: 12, y: 5, width: 26, height: 26)
    forward.frame = NSRect(x: 82, y: 5, width: 26, height: 26)
    let extra: CGFloat = wide ? 76 : 0
    lower.frame = NSRect(x: round((w - bar) / 2), y: 12, width: bar, height: 36)
    upper.frame = NSRect(x: w - 213, y: h - (isFull ? 48 : 80), width: 201, height: 36)
    volume.frame = NSRect(x: 22, y: 5, width: 129, height: 26)
    audio.frame = NSRect(x: 157, y: 5, width: 28, height: 26)
    pause.frame = NSRect(x: wide ? 47 : 10, y: 5, width: 27, height: 26)
    time.frame = NSRect(x: 41 + extra, y: 10, width: 53, height: 16)
    seek.frame = NSRect(x: 99 + extra, y: 5, width: bar - 194 - extra, height: 26)
    duration.frame = NSRect(x: bar - 93, y: 10, width: 57, height: 16)
    speed.frame = NSRect(x: bar - 41, y: 5, width: 28, height: 26)
  }
  func reveal() {
    guard !closing && window.isVisible && playbackError == nil else { return }
    if lower.alphaValue < 1 {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.12
        lower.animator().alphaValue = 1
        upper.animator().alphaValue = 1
      }
    }
    scheduleHide(1.65)
  }
  func scheduleHide(_ delay: TimeInterval) {
    hideTimer?.invalidate()
    guard !audioOnly else { return }
    hideTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
      guard let self else { return }
      let mouse = self.window.mouseLocationOutsideOfEventStream
      if self.lower.frame.contains(mouse) || self.upper.frame.contains(mouse) { return }
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.24
        self.lower.animator().alphaValue = 0
        self.upper.animator().alphaValue = 0
      }
    }
  }
  @objc func doClose() { dismiss() }
  @objc func jump(_ sender: NSButton) {
    guard let p = player else { return }
    let target = min(seek.maxValue, max(0, number(p, "time-pos") + (sender === back ? -15 : 15)))
    _ = seekTo(p, target, 1)
    reveal()
  }
  @objc func full() {
    if isFull || !audioOnly { window.toggleFullScreen(nil) }
  }
  @objc func turn() {
    guard let p = player else { return }
    rotation = (rotation + 270) % 360
    change(p, "video-rotate", Double(rotation))
    let id = sessionID
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
      if self.sessionID == id && !self.closing { self.needsFit = true }
    }
  }
  @objc func shareFile() {
    guard let url = file else { return }
    NSSharingServicePicker(items: [url]).show(
      relativeTo: share.bounds, of: share, preferredEdge: .minY)
  }
  @objc func openDefault() {
    guard let url = file else { return }
    if NSWorkspace.shared.open(url) {
      finder = nil
      dismiss()
    }
  }
  @objc func mute() {
    if volume.doubleValue > 0 {
      oldVolume = volume.doubleValue
      volume.doubleValue = 0
    } else {
      volume.doubleValue = oldVolume
    }
    adjust()
  }
  @objc func speedMenu() {
    let menu = NSMenu()
    for value in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0] {
      let item = menu.addItem(
        withTitle: "\(value)×", action: #selector(setSpeed), keyEquivalent: "")
      item.representedObject = value
      item.target = self
      item.state = value == rate ? .on : .off
    }
    menu.popUp(positioning: nil, at: .zero, in: speed)
  }
  @objc func setSpeed(_ item: NSMenuItem) {
    if let p = player, let value = item.representedObject as? Double {
      rate = value
      change(p, "speed", rate)
    }
  }
  @objc func loopMenu() {
    let menu = NSMenu()
    for (index, title) in [tr("pointA"), tr("pointB"), tr("clear")].enumerated() {
      let item = menu.addItem(withTitle: title, action: #selector(setLoop), keyEquivalent: "")
      item.target = self
      item.tag = index
    }
    appendTrackMenus(to: menu)
    menu.popUp(positioning: nil, at: .zero, in: clips)
  }
  @objc func setLoop(_ item: NSMenuItem) {
    guard let p = player else { return }
    if item.tag == 2 {
      clearLoop(p)
    } else {
      change(p, item.tag == 0 ? "ab-loop-a" : "ab-loop-b", number(p, "time-pos"))
    }
  }
  func clock(_ t: Double) -> String {
    let n = t.isFinite ? Int(max(0, min(t, 9_999_999))) : 0
    return n >= 3600
      ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60)
      : String(format: "%02d:%02d", n / 60, n % 60)
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    LoginItemService.system.applyDefaultIfNeeded(at: Bundle.main.bundleURL)
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    status.button?.image = symbol("film", 18)
    status.button?.toolTip = "QuickPlus"
    let menu = NSMenu()
    status.menu = menu
    @discardableResult
    func item(_ key: String, _ action: Selector, _ shortcut: String = "") -> NSMenuItem {
      let entry = menu.addItem(withTitle: tr(key), action: action, keyEquivalent: shortcut)
      entry.representedObject = key
      return entry
    }
    covers = Covers()
    covers.start()
    covers.onChange = { [weak self] in self?.refreshThumbnailStatus() }
    item("open", #selector(choose), "o")
    item("settings", #selector(showSettings), ",")
    menu.addItem(.separator())
    item("quit", #selector(quit), "q")
    for item in menu.items where item.target == nil { item.target = self }
    refreshThumbnailStatus()
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.minSize = NSSize(width: 300, height: 180)
    window.animationBehavior = .none
    window.collectionBehavior = [.fullScreenPrimary, .moveToActiveSpace]
    configure()
    window.center()
    setupTap()
    Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in self.setupTap() }
  }
  @objc func quit() {
    stop()
    NSApp.terminate(nil)
  }
  @objc func choose() {
    NSApp.activate(ignoringOtherApps: true)
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    if panel.runModal() == .OK, let url = panel.url,
      Video().accepts(url) || Audio().accepts(url)
    {
      endFollowing()
      pending = false
      show(url)
    }
  }
  @objc func toggle() {
    guard let p = player else { return }
    if number(p, "eof-reached") > 0 { _ = seekTo(p, 0, 1) }
    let next = !paused
    guard setPaused(p, next ? 1 : 0) >= 0 else { return }
    waitingForStart = false
    paused = next
    schedulePlaybackTimer()
    pause.image = symbol(paused ? "play" : "pause", 16)
    reveal()
  }
  @objc func scrub() {
    guard let p = player else { return }
    if seek.isTrackingMouse {
      scrubbing.update(seek.doubleValue)
      time.stringValue = clock(seek.doubleValue)
    } else {
      _ = seekTo(p, seek.doubleValue, 1)
    }
  }
  func finishScrub() {
    guard let p = player, let target = scrubbing.end() else { return }
    _ = seekTo(p, target, 1)
  }
  @objc func adjust() {
    if muted != (volume.doubleValue == 0) {
      muted = volume.doubleValue == 0
      audio.image = symbol(muted ? "volume-x" : "volume-2")
    }
    if let p = player { change(p, "volume", volume.doubleValue) }
  }
  func stop() {
    waitingForStart = false
    hideTimer?.invalidate()
    timer?.invalidate()
    timer = nil
    sessionID &+= 1
    scrubbing = ScrubState()
    if let p = player { _ = setPaused(p, 1) }
    session = nil
    image.image = nil
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    dismiss()
    return false
  }
  // Finder reports accessibility coordinates relative to the top of the primary display.
  var origin: CGPoint?
  var awaitingFrame = false
  var overlay: NSWindow?
  var followTimer: Timer?
  var candidate: URL?
  var candidateSince: TimeInterval = 0
  var observedSelection: URL?
  var watchingNative = false
  var nativeDeadline = 0.0
  var evaluating: Task<Void, Never>?
  var lastFollowCheck = 0.0

  var directSwitch = false
}
