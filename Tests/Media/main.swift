// Offscreen integration test. No Finder, automation, permission requests,
// speakers, user media or user preferences.
import Cocoa

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let controller = Controller()
precondition(Bundle.main.bundleIdentifier!.contains(".MediaTest."))
let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func file(_ name: String) -> URL { dir.appendingPathComponent(name) }
func check(_ passed: Bool, _ label: String) {
  if !passed {
    print("FAILED: " + label)
    exit(1)
  }
}
@MainActor func waitFor(_ label: String, _ test: () -> Bool) {
  let until = Date().addingTimeInterval(2)
  while Date() < until, !test() {
    RunLoop.main.run(until: Date().addingTimeInterval(0.012))
  }
  check(test(), label)
}
@MainActor func testPlayback(_ prepared: PlaybackSession) {
  let c = controller
  c.window.isReleasedWhenClosed = false
  c.window.delegate = c
  c.presentWindow = { _ in }  // No activation or ordering.
  c.configure()
  c.show(file("matroska.mka"), route: .audio(prepared))
  check(c.session === prepared && !c.infoCard.isHidden && c.audioOnly, "reuse prepared audio")
  check(c.rotate.isHidden && c.lower.alphaValue == 1 && c.upper.alphaValue == 1, "audio controls")
  check(!c.window.isVisible && c.image.image == nil, "no video dependency")
  let p = prepared.raw
  waitFor("audio startup") { number(p, "time-pos") > 0.12 }
  check(!c.waitingForStart && c.seek.isEnabled && c.seek.maxValue > 2, "audio duration")
  check(String(cString: audioTitle(p)) == "QuickPlus", "title")
  check(String(cString: audioArtist(p)) == "Test", "artist")
  c.toggle()
  check(c.paused && c.timer?.timeInterval == 0.1, "pause throttles timer")
  c.volume.doubleValue = 37
  c.mute()
  check(c.volume.doubleValue == 0, "mute")
  c.mute()
  check(c.volume.doubleValue == 37, "unmute")
  c.scrubbing.begin()
  for i in 1...20 { c.scrubbing.update(Double(i) / 20) }
  check(c.scrubbing.preview(at: 1) == 1, "coalesce")
  c.scrubbing.update(1.51)
  check(c.scrubbing.preview(at: 1.01) == nil, "throttle")
  c.finishScrub()
  // ao=null can report the queued audio buffer start while paused.
  // Check the actual clock after playback resumes, not that transient value.
  c.toggle()
  waitFor("final audio seek") {
    let position = number(p, "time-pos")
    return position >= 1.50 && position < 1.75
  }
  change(p, "quickplus-nonexistent-property", 1)
  waitFor("property failure must not stop playback") { number(p, "time-pos") > 1.65 }
  check(c.session === prepared && c.playbackError == nil, "nonfatal property reply")
  waitFor("EOF") { c.paused }
  c.toggle()
  waitFor("replay") { number(p, "time-pos") > 0 && number(p, "time-pos") < 1 }
  c.scrubbing.begin()
  c.scrubbing.update(2)
  c.show(file("bad.ogg"), silent: true)
  waitFor("visible error") { c.playbackError != nil }
  check(!c.infoCard.isHidden && !c.playbackDetail.isEmpty, "error detail")
  for name in ["vp9.mp4", "pack.wv", "silent.mp4", "wm.wma", "vp9.mp4"] {
    c.directSwitch = true
    c.show(file(name), silent: true)
  }
  c.finishScrub()
  waitFor("last video plays") {
    guard let p = c.player else { return false }
    return c.presentedFrame && !c.waitingForStart && number(p, "time-pos") > 0.15
  }
  check(c.file == file("vp9.mp4") && c.infoCard.isHidden && !c.audioOnly, "switch isolation")
  check(c.playbackError == nil && c.seek.doubleValue < 1, "no stale seek or error")
  c.toggle()
  c.scrubbing.begin()
  c.scrubbing.update(1.12)
  c.draw()
  c.scrubbing.update(1.54)
  c.finishScrub()
  waitFor("video exact seek after keyframe") {
    guard let p = c.player else { return false }
    return abs(number(p, "time-pos") - 1.54) < 0.06
  }
  c.directSwitch = true
  c.show(file("tracks.mkv"), silent: true)
  func choices(_ key: String) -> [NSMenuItem] {
    let menu = NSMenu()
    c.appendTrackMenus(to: menu)
    return menu.item(withTitle: tr(key))?.submenu?.items ?? []
  }
  waitFor("embedded track menus") {
    choices("audioTrack").count == 2 && choices("subtitles").count == 2 && !c.waitingForStart
  }
  func select(_ option: NSMenuItem) {
    check(app.sendAction(option.action!, to: option.target, from: option), "track menu dispatch")
  }
  select(choices("audioTrack")[1])
  waitFor("switch to second audio track") { choices("audioTrack").last?.state == .on }
  select(choices("subtitles")[0])
  waitFor("enable subtitle") { choices("subtitles").first?.state == .on }
  select(choices("subtitles")[1])
  waitFor("disable subtitle") { choices("subtitles").last?.state == .on }
  print("Embedded audio and subtitle menu switching passed")
  c.stop()
  check(c.timer == nil && c.player == nil && !c.waitingForStart, "closed session")
  print("Offscreen playback, controls, errors, replay, rapid switching and seek passed")
}

@MainActor func run() async {
  check(Audio.formats.isDisjoint(with: Video.formats), "thumbnail exclusion")
  for (name, expected) in [
    ("native.mp4", "native"), ("silent.mp4", "native"), ("vp9.mp4", "video"),
    ("dts.mp4", "video"), ("bad.ogg", "native"), ("unknown.txt", "native"),
    ("ok.mp3", "native"), ("ok.m4a", "native"), ("ok.wav", "native"),
    ("ok.aiff", "native"), ("ok.flac", "auto"), ("ogg.ogg", "auto"),
    ("opus.opus", "auto"), ("ogg-flac.oga", "auto"), ("wm.wma", "audio"),
    ("pack.wv", "audio"), ("matroska.mka", "audio"),
  ] {
    let url = file(name)
    let isAudio = Audio().accepts(url)
    let native = isAudio ? await Audio().isNative(url) : false
    let route = await PreviewRoute.resolve(url, allVideos: false, silent: true)
    let actual: String
    switch route {
    case .native: actual = "native"
    case .video: actual = "video"
    case .audio(let session):
      check(audioReady(session.raw) != 0, "decoder evidence for " + name)
      actual = "audio"
    }
    print(name, actual)
    let target = expected == "auto" ? (native ? "native" : "audio") : expected
    check(actual == target, "routing " + name + " → " + target)
    if isAudio && native {
      if case .native = await PreviewRoute.resolve(url, allVideos: true, silent: true) {} else {
        check(false, "all-videos must not capture audio " + name)
      }
    }
  }
  let forced = await PreviewRoute.resolve(file("native.mp4"), allVideos: true, silent: true)
  if case .video = forced {} else { check(false, "all-videos override") }
  guard case .audio(let session) = await PreviewRoute.resolve(
    file("matroska.mka"), allVideos: true, silent: true)
  else { check(false, "missing enhanced audio"); return }
  testPlayback(session)
  exit(0)
}

Task { @MainActor in await run() }
RunLoop.main.run()
