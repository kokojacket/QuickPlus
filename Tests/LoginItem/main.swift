// Never register a login item or open System Settings in a test.
import Cocoa
import ServiceManagement

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let controller = Controller()
let domain = Bundle.main.bundleIdentifier!
precondition(domain.hasPrefix("io.github.kokojacket.QuickPlus.LoginTest."))

func check(_ condition: Bool, _ message: String) {
  guard condition else {
    print("FAILED: " + message)
    exit(1)
  }
}

@MainActor func testSettings() {
  controller.covers = Covers()
  // Exercise the production reader with the signed, disposable bundle.
  // All button clicks below target a different window backed by the fake.
  let initial = SMAppService.mainApp.status
  let reader = SettingsWindow(owner: controller, trusted: { false })
  let actual = reader.contentView!.subviews.first {
    $0.identifier?.rawValue == "launchAtLogin"
  } as! NSButton
  check(!reader.isVisible && actual.state == (initial == .enabled ? .on : .off), "native status")
  check(initial == SMAppService.mainApp.status, "read-only settings initialization")
  print("Read-only macOS status for disposable bundle:", initial.rawValue)

  var status: SMAppService.Status = .notRegistered
  var requests: [Bool] = []
  var opened = 0
  var deny = false, requireApproval = false
  func change(_ on: Bool) throws {
    requests.append(on)
    if deny { throw CocoaError(.fileWriteNoPermission) }
    status = on ? (requireApproval ? .requiresApproval : .enabled) : .notRegistered
  }
  let service = LoginItemService(
    status: { status }, register: { try change(true) }, unregister: { try change(false) },
    openSettings: { opened += 1 })
  let window = SettingsWindow(owner: controller, trusted: { false }, loginService: service)
  let content = window.contentView!
  func control(_ name: String) -> NSView {
    content.subviews.first { $0.identifier?.rawValue == name }!
  }
  let toggle = control("launchAtLogin") as! NSButton
  let loginItems = control("loginItems") as! NSButton
  let message = control("loginStatus") as! NSTextField
  let languages = content.subviews.compactMap { $0 as? NSPopUpButton }.first!
  func returnedFromSystemSettings() {
    NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: app)
  }
  func checkLayout() {
    for view in [toggle, loginItems, message] as [NSView] {
      check(content.bounds.contains(view.frame), "outside window")
      check(view.intrinsicContentSize.width <= view.frame.width + 1,
        "clipping " + (view.identifier?.rawValue ?? "") + " " + AppLanguage.current.rawValue)
      check(!languages.frame.intersects(view.frame), "overlaps language picker")
    }
    check(!toggle.frame.intersects(message.frame) && !message.frame.intersects(loginItems.frame),
      "login row overlaps")
  }
  check(!window.isVisible && toggle.state == .off && toggle.isEnabled, "unregistered")
  check(requests.isEmpty && opened == 0, "opening settings never registers")
  let installed = URL(fileURLWithPath: "/Applications/QuickPlus.app")
  let local = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Applications/QuickPlus.app")
  func reset(_ initial: SMAppService.Status) {
    UserDefaults.standard.removePersistentDomain(forName: domain)
    requests.removeAll()
    status = initial
  }

  for prior in [SMAppService.Status.enabled, .requiresApproval] {
    reset(prior)
    service.applyDefaultIfNeeded(at: installed)
    check(requests.isEmpty && status == prior && opened == 0, "respect existing system choice")
    status = .notRegistered
    service.applyDefaultIfNeeded(at: installed)
    check(requests.isEmpty, "respect subsequent system removal")
  }
  reset(.notFound)
  deny = true
  service.applyDefaultIfNeeded(at: local)
  service.applyDefaultIfNeeded(at: local)
  window.refresh()
  check(toggle.state == .off && message.stringValue == tr("loginEnableFailed"), "initial error")
  check(requests == [true] && service.defaultFailed, "do not retry without a click")
  deny = false
  toggle.performClick(nil)
  check(toggle.state == .on && !service.defaultFailed, "explicit retry")
  reset(.notRegistered)
  requireApproval = true
  service.applyDefaultIfNeeded(at: installed)
  service.applyDefaultIfNeeded(at: installed)
  window.refresh()
  check(requests == [true] && opened == 0 && toggle.state == .off, "no approval loop")
  check(message.stringValue == tr("loginApproval"), "first-run approval")
  requireApproval = false

  reset(.notRegistered)
  service.applyDefaultIfNeeded(at: Bundle.main.bundleURL)
  service.applyDefaultIfNeeded(at: URL(fileURLWithPath: "/Volumes/QuickPlus/QuickPlus.app"))
  check(requests.isEmpty, "skip developer builds and mounted images")
  service.applyDefaultIfNeeded(at: installed)
  window.refresh()
  check(toggle.state == .on && requests == [true] && message.stringValue.isEmpty, "default on")
  toggle.performClick(nil)
  service.applyDefaultIfNeeded(at: installed)
  service.applyDefaultIfNeeded(at: local)
  check(toggle.state == .off && requests == [true, false], "opt-out survives launch and upgrade")
  print("First launch: one request, no retries, no DMG registration, consent and opt-out passed")

  status = .enabled
  returnedFromSystemSettings()
  check(toggle.state == .on, "enabled externally")
  status = .notRegistered
  NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
  check(toggle.state == .off && requests == [true, false], "removed externally")
  // A last-minute external change must not trigger a duplicate registration.
  status = .enabled
  toggle.performClick(nil)
  check(toggle.state == .on && requests == [true, false], "stale click")
  requireApproval = true
  status = .notRegistered
  window.refresh()
  toggle.performClick(nil)
  check(toggle.state == .off && message.stringValue == tr("loginApproval"), "approval pending")
  check(requests == [true, false, true] && opened == 0, "no implicit settings pane")
  toggle.performClick(nil)
  check(opened == 1 && requests.count == 3 && toggle.state == .off, "no repeated registration")
  loginItems.performClick(nil)
  check(opened == 2, "explicit login items button")
  status = .enabled
  returnedFromSystemSettings()
  check(toggle.state == .on && message.stringValue.isEmpty, "approved by macOS")
  print("Settings: toggle, external changes, stale clicks and approval passed")

  deny = true
  for (language, title) in [(AppLanguage.simplifiedChinese, "登录时自动启动"),
                            (.english, "Open at Login"), (.japanese, "ログイン時に開く")] {
    AppLanguage.current = language
    status = .requiresApproval
    window.refresh()
    check(toggle.title == title && loginItems.title == tr("openLoginItems"), "localized controls")
    check(message.stringValue == tr("loginApproval") && toggle.state == .off, "consent revoked")
    checkLayout()
    status = .notRegistered
    window.refresh()
    toggle.performClick(nil)
    check(toggle.state == .off && message.stringValue == tr("loginEnableFailed"), "failed enable")
    checkLayout()
    status = .enabled
    window.refresh()
    toggle.performClick(nil)
    check(toggle.state == .on && message.stringValue == tr("loginDisableFailed"), "failed disable")
    checkLayout()
    status = .notFound
    window.refresh()
    check(toggle.isEnabled && toggle.state == .off && loginItems.isEnabled, "fresh bundle")
    check(message.stringValue == tr("loginUnknown"), "unknown status")
    checkLayout()
    toggle.performClick(nil)
    check(toggle.state == .off && message.stringValue == tr("loginEnableFailed"), "still unknown")
    print("Settings: registration failures, unknown status and layout passed:", title)
  }
  deny = false
  requireApproval = false
  toggle.performClick(nil)
  check(toggle.state == .on && message.stringValue.isEmpty, "retry after notFound")
  check(requests.count == 13 && opened == 2 && !window.isVisible, "isolated actions only")
  UserDefaults.standard.removePersistentDomain(forName: domain)
}

MainActor.assumeIsolated { testSettings() }
