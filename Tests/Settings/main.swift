// Run only via Tests/Settings/run.sh, with its disposable application domain.
import Cocoa

let app = NSApplication.shared
let controller = Controller()
let domain = Bundle.main.bundleIdentifier!
precondition(domain.hasPrefix("io.github.kokojacket.QuickPlus.SettingsTest."))
let defaults = UserDefaults.standard
let phase = CommandLine.arguments[1]
let expectedLanguage = CommandLine.arguments[2]
let expectedTitle = ["en": "Settings…", "ja": "設定…", "zh-Hans": "设置…"][expectedLanguage]!
func check(_ ok: Bool, _ reason: String) {
  if !ok {
    print("FAILED:", reason)
    exit(1)
  }
}
if phase == "first" {
  defaults.removePersistentDomain(forName: domain)
  check(
    !controller.allVideos && !defaults.bool(forKey: "coversDisabled"), "fresh preference defaults")
  defaults.set(true, forKey: "coversDisabled")
  defaults.set(true, forKey: "allVideos")
}
check(defaults.bool(forKey: "coversDisabled"), "isolated preferences")
check(tr("settings") == expectedTitle, "launch language: " + tr("settings"))
check(AppLanguage.current == (phase == "second" ? .japanese : .system), "persisted choice")
if phase == "last" {
  check(defaults.object(forKey: AppLanguage.preferenceKey) == nil, "system override removed")
  defaults.removePersistentDomain(forName: domain)
  defaults.synchronize()
  print("Restored system language:", expectedTitle)
  exit(0)
}

func descendants(_ view: NSView) -> [NSView] {
  [view] + view.subviews.flatMap(descendants)
}

app.delegate = controller
app.setActivationPolicy(.accessory)
@MainActor func runSettingsChecks() {
  guard let menu = controller.status?.menu,
    let entry = menu.items.first(where: { $0.action == #selector(Controller.showSettings) })
  else {
    print("Missing status menu")
    exit(1)
  }
  check(entry.title == expectedTitle && entry.keyEquivalent == ",", "Settings menu entry")
  check(controller.settings == nil, "no forced startup window")
  check(
    menu.items.compactMap { $0.representedObject as? String } == ["open", "settings", "quit"],
    "only frequent actions")
  check(menu.items.filter { !$0.isSeparatorItem }.count == 3, "no duplicate preferences")
  controller.finderAccess = .denied
  menu.performActionForItem(at: menu.index(of: entry))
  guard let window = controller.settings, let view = window.contentView,
    let popup = descendants(view).compactMap({ $0 as? NSPopUpButton }).first
  else {
    print("Missing settings window")
    exit(1)
  }
  check(window.isVisible, "menu action presents window")
  check(
    popup.selectedItem?.representedObject as? String == AppLanguage.current.rawValue,
    "selected choice")
  check(popup.numberOfItems == AppLanguage.allCases.count, "language count")
  check(controller.localizedButtons.count == 10, "preview controls")
  @MainActor func button(_ id: String, in root: NSView) -> NSButton {
    descendants(root).compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == id }!
  }
  let all = button("all", in: view)
  let fill = button("fill", in: view)
  check(
    all.state == (phase == "first" ? .on : .off) && fill.state == .off,
    "legacy flags and saved routing")
  let undo = button("undo", in: view)
  undo.performClick(nil)
  guard let sheet = window.attachedSheet else {
    print("Missing undo confirmation")
    exit(1)
  }
  check(!controller.covers.restoring, "no cleanup before confirmation")
  window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
  check(!controller.covers.restoring && !controller.covers.enabled, "cancelled cleanup")
  all.performClick(nil)
  check(defaults.bool(forKey: "allVideos") == (phase != "first"), "routing checkbox persisted")
  fill.performClick(nil)
  check(
    controller.covers.enabled && !defaults.bool(forKey: "coversDisabled"),
    "inverted thumbnail key on")
  fill.performClick(nil)
  check(
    !controller.covers.enabled && defaults.bool(forKey: "coversDisabled"),
    "inverted thumbnail key off")
  @MainActor func checkPauseAndRecovery() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("QuickPlusTest-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    let old = controller.covers!
    defer {
      controller.covers = old
      controller.refreshThumbnailStatus()
      try? fm.removeItem(at: root)
    }
    let folder = root.appendingPathComponent("Icons")
    let file = root.appendingPathComponent("Sample.mp4")
    let original = Data(repeating: 0x5a, count: 4096)
    try original.write(to: file)
    let icon = NSImage(size: NSSize(width: 64, height: 64))
    icon.lockFocus()
    NSColor.systemBlue.setFill()
    NSBezierPath(rect: NSRect(origin: .zero, size: icon.size)).fill()
    icon.unlockFocus()
    let stamp = VideoStamp(file)!
    let retry = button("retryThumbnails", in: view)
    let status = descendants(view).compactMap { $0 as? NSTextField }.first {
      $0.identifier?.rawValue == "thumbnailMessage"
    }!
    func attach(_ covers: Covers) {
      controller.covers = covers
      covers.onChange = old.onChange
      controller.refreshThumbnailStatus()
    }
    attach(Covers(ledger: folder))
    check(retry.isHidden && !retry.isEnabled, "no retry while disabled")
    fill.performClick(nil)
    check(controller.covers.enabled, "generation on")
    // A file at the ledger directory blocks record creation before any icon write.
    try original.write(to: folder)
    controller.covers.saveCover(icon, at: file, expected: stamp)
    check(controller.covers.pauseReason == .folder && fill.state == .on, "paused, not disabled")
    check(try Data(contentsOf: folder) == original && safeIconTarget(file), "safe folder failure")
    check(!defaults.bool(forKey: "coversDisabled"), "pause does not mutate checkbox preference")
    check(status.stringValue == tr("pauseFolder") && entry.title == tr("settingsPaused"), "pause UI")
    check(retry.isEnabled && !retry.isHidden && retry.title == tr("retry"), "retry UI")
    check(!retry.frame.intersects(undo.frame), "retry does not overlap undo")
    if let path = ProcessInfo.processInfo.environment["QP_TEST_SNAPSHOTS"],
      let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: path).appendingPathComponent("paused-" + AppLanguage.current.rawValue + ".png"))
    }
    attach(Covers(ledger: folder))
    check(controller.covers.enabled && controller.covers.pauseReason == .folder, "restored pause")
    retry.performClick(nil)
    check(controller.covers.pauseReason == .folder && safeIconTarget(file), "failed retry stays paused")
    try fm.removeItem(at: folder)
    controller.covers.saveCover(icon, at: file, expected: stamp)
    check(!fm.fileExists(atPath: folder.path) && safeIconTarget(file), "blocked while paused")
    retry.performClick(nil)
    check(controller.covers.pauseReason == nil && retry.isHidden, "retry recovered")
    check(entry.title == tr("settings") && status.stringValue == tr("thumbnailHint"), "UI restored")
    check(try fm.contentsOfDirectory(atPath: folder.path).isEmpty, "no leftover test files")
    // A directory at the final record path forces atomic save to fail after setIcon.
    let record = folder.appendingPathComponent(stamp.key + ".json")
    try fm.createDirectory(at: record, withIntermediateDirectories: false)
    controller.covers.saveCover(icon, at: file, expected: stamp)
    check(controller.covers.pauseReason == .save && status.stringValue == tr("pauseSave"), "save failure")
    check(safeIconTarget(file) && VideoStamp(file) == stamp, "icon rollback, mtime intact")
    try fm.removeItem(at: record)
    retry.performClick(nil)
    controller.covers.saveCover(icon, at: file, expected: stamp)
    let saved = try JSONDecoder().decode(GeneratedIcon.self, from: Data(contentsOf: record))
    check(!saved.digest.isEmpty && saved.digest == forkHash(file), "success recorded after retry")
    check(try Data(contentsOf: file) == original && VideoStamp(file) == stamp, "file unchanged")
    check(Covers(ledger: folder).pauseReason == nil, "recovered across restart")
    check(ThumbnailPause.storageError(CocoaError(.fileWriteOutOfSpace), fallback: .save) == .space,
      "disk space cause")
    fill.performClick(nil)
    controller.covers.retryGeneration()
    check(!controller.covers.enabled && retry.isHidden, "retry cannot override opt-out")
    print("Pause, rollback and retry passed:", AppLanguage.current.rawValue)
  }
  @MainActor func choose(_ language: AppLanguage, _ expected: String, _ title: String) {
    popup.selectItem(at: popup.indexOfItem(withRepresentedObject: language.rawValue))
    check(popup.sendAction(popup.action, to: popup.target), "language action")
    check(AppLanguage.current == language, "preference update")
    check(entry.title == expected && window.title == title, "live menu and window: " + entry.title)
    check(button("finderAccess", in: view).title == tr("openAutomation"), "denied Finder route")
    check(button("accessibility", in: view).title == tr("openAccessibility"), "accessibility label")
    let fullDisk = button("fullDisk", in: view)
    check(
      fullDisk.title == tr("openFullDisk") && fullDisk.toolTip == tr("manualFullDisk"),
      "localized disk access")
    check(fill.title == tr("fill") && undo.title == tr("undo") + "…", "cover labels")
    check(
      fill.state == .off && controller.allVideos == (phase != "first"), "nonlanguage preferences")
    for control in [
      all, fill, undo, fullDisk, button("accessibility", in: view),
      button("finderAccess", in: view),
    ] {
      check(
        control.intrinsicContentSize.width <= control.frame.width + 2,
        "clipped button: " + control.title)
    }
    check(controller.localizedButtons.allSatisfy { $0.0.toolTip == tr($0.1) }, "preview labels")
    view.layoutSubtreeIfNeeded()
    let labels = descendants(view).compactMap { $0 as? NSTextField }
    let info = Bundle.main.infoDictionary!
    let version = info["CFBundleShortVersionString"] as! String
    let build = info["CFBundleVersion"] as! String
    check(
      labels.contains { $0.stringValue == String(format: tr("version"), version, build) },
      "version from bundle")
    check(
      labels.contains { $0.stringValue == tr("fullDiskHint") && $0.stringValue.contains(tr("fullDisk")) },
      "scope warning and parent-pane fallback")
    check(labels.contains { $0.stringValue == tr("fullDisk") }, "full disk access label")
    check(labels.contains { $0.stringValue == tr("language") }, "language label")
    check(popup.item(at: 0)?.title == tr("systemLanguage"), "system label")
    check(view.bounds.contains(popup.frame) && popup.frame.width > 100, "layout")
    for label in labels where !label.stringValue.isEmpty {
      let frame = label.convert(label.bounds, to: view)
      check(
        view.bounds.insetBy(dx: -1, dy: -1).contains(frame), "clipped label: " + label.stringValue)
    }
    if ProcessInfo.processInfo.environment["QP_TEST_SNAPSHOTS"] != nil {
      view.wantsLayer = true
      view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
      view.displayIfNeeded()
    }
    if let folder = ProcessInfo.processInfo.environment["QP_TEST_SNAPSHOTS"],
      let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
    {
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try! bitmap.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: folder).appendingPathComponent(language.rawValue + ".png"))
    }
    try! checkPauseAndRecovery()
    print(window.title, version, build, popup.title)
  }
  if phase == "first" {
    choose(.simplifiedChinese, "设置…", "QuickPlus 设置")
    choose(.english, "Settings…", "QuickPlus Settings")
    choose(.japanese, "設定…", "QuickPlus 設定")
  } else {
    choose(.system, "Settings…", "QuickPlus Settings")
  }
  window.performClose(nil)
  check(!window.isVisible, "close settings")
  let event = NSEvent.keyEvent(
    with: .keyDown, location: .zero, modifierFlags: .command,
    timestamp: 0, windowNumber: controller.window.windowNumber, context: nil,
    characters: ",", charactersIgnoringModifiers: ",", isARepeat: false, keyCode: 43)!
  check(controller.window.performKeyEquivalent(with: event), "preview shortcut")
  check(window.isVisible && window === controller.settings, "reuse settings")
  window.performClose(nil)
  var trusted = false
  var urls: [URL] = []
  let panel = SettingsWindow(
    owner: controller, trusted: { trusted },
    openPane: {
      urls.append($0)
      return true
    })
  let panelView = panel.contentView!
  let status = descendants(panelView).compactMap { $0 as? NSTextField }.first {
    $0.identifier?.rawValue == "accessStatus"
  }!
  check(status.stringValue == tr("denied"), "untrusted status")
  button("accessibility", in: panelView).performClick(nil)
  check(
    urls.last?.absoluteString
      == "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
    "accessibility destination")
  trusted = true
  NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: panel)
  check(status.stringValue == tr("authorized"), "refresh on return")
  trusted = false
  NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: app)
  check(status.stringValue == tr("denied"), "refresh on activation")
  button("finderAccess", in: panelView).performClick(nil)
  check(urls.last?.query == "Privacy_Automation", "automation destination")
  check(urls.count == 2, "no unsolicited permission requests")
  button("fullDisk", in: panelView).performClick(nil)
  check(
    urls.count == 3
      && urls.last?.absoluteString
        == "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
    "full disk access destination")
  check(!trusted && status.stringValue == tr("denied"), "navigation never grants access")
  let failure = SettingsWindow(owner: controller, trusted: { false }, openPane: { _ in false })
  failure.makeKeyAndOrderFront(nil)
  button("fullDisk", in: failure.contentView!).performClick(nil)
  guard let sheet = failure.attachedSheet, let body = sheet.contentView else {
    print("FAILED: missing manual fallback")
    exit(1)
  }
  check(
    descendants(body).compactMap { ($0 as? NSTextField)?.stringValue }.contains(
      tr("manualFullDisk")), "manual fallback instructions")
  failure.endSheet(sheet, returnCode: .alertFirstButtonReturn)
  failure.performClose(nil)
  defaults.synchronize()
  // Opt in only for a live navigation check. Verify the visible pane title, not
  // just URL dispatch, and never change any permission in System Settings.
  if phase == "first", ProcessInfo.processInfo.environment["QP_TEST_OPEN_FULL_DISK"] == "1" {
    button("fullDisk", in: view).performClick(nil)
  }
  print("Settings smoke test passed:", phase)
  exit(0)
}
let observer = NotificationCenter.default.addObserver(
  forName: NSApplication.didFinishLaunchingNotification, object: app, queue: .main
) { _ in DispatchQueue.main.async { runSettingsChecks() } }
DispatchQueue.main.asyncAfter(deadline: .now() + 10) { check(false, "launch timeout") }
app.run()
