import Cocoa

@MainActor
final class SettingsWindow: NSWindow {
  private unowned let owner: Controller
  private let updates: SettingsUpdates
  private let login: SettingsLoginItem
  private let versionLabel = NSTextField(labelWithString: "")
  private let languages = NSPopUpButton(frame: .zero, pullsDown: false)
  private let allVideos = NSButton(checkboxWithTitle: "", target: nil, action: nil)
  private let thumbnails = NSButton(checkboxWithTitle: "", target: nil, action: nil)
  private let remove = NSButton()
  private let retry = NSButton()
  private let thumbnailHint = NSTextField(wrappingLabelWithString: "")
  private let access = NSButton()
  private let finder = NSButton()
  private let fullDisk = NSButton()
  private let accessStatus = NSTextField(labelWithString: "")
  private let finderStatus = NSTextField(labelWithString: "")
  private var labels: [(NSTextField, String)] = []
  private let openPane: (URL) -> Bool
  private let trusted: () -> Bool

  init(
    owner: Controller, trusted: @escaping () -> Bool = { AXIsProcessTrusted() },
    updateClient: UpdateClient = UpdateClient(),
    loginService: LoginItemService = .system,
    openPane: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }
  ) {
    self.owner = owner
    self.updates = SettingsUpdates(client: updateClient, open: openPane)
    self.login = SettingsLoginItem(service: loginService)
    self.trusted = trusted
    self.openPane = openPane
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 524, height: 668),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

    let content = contentView!
    // One compact, fixed-width pane. The layout is anchored from the top;
    // descriptive text has a second line available in every supported locale.
    var offset: CGFloat = 0
    func place(_ view: NSView, _ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) {
      view.frame = NSRect(
        x: x, y: content.bounds.height - top - offset - height, width: width, height: height)
      content.addSubview(view)
    }
    func separator(_ top: CGFloat) {
      let line = NSBox()
      line.boxType = .separator
      place(line, 26, top, 472, 1)
    }
    func label(_ key: String, _ top: CGFloat, _ width: CGFloat = 470, heading: Bool = false) {
      let field = NSTextField(labelWithString: "")
      field.font = .systemFont(ofSize: 13, weight: heading ? .semibold : .regular)
      place(field, 28, top, width, 19)
      labels.append((field, key))
    }
    func hint(_ key: String, _ top: CGFloat) {
      let field = NSTextField(wrappingLabelWithString: "")
      field.font = .systemFont(ofSize: 12)
      field.textColor = .secondaryLabelColor
      field.maximumNumberOfLines = 2
      place(field, 28, top, 468, 36)
      labels.append((field, key))
    }
    func action(_ button: NSButton, _ id: String, _ selector: Selector) {
      button.identifier = NSUserInterfaceItemIdentifier(id)
      button.target = self
      button.action = selector
    }
    let icon = NSImageView(image: NSApp.applicationIconImage)
    icon.imageScaling = .scaleProportionallyUpOrDown
    place(icon, 22, 12, 58, 58)
    let name = NSTextField(labelWithString: "QuickPlus")
    name.font = .systemFont(ofSize: 20, weight: .semibold)
    place(name, 91, 17, 400, 26)
    versionLabel.isSelectable = true
    versionLabel.textColor = .secondaryLabelColor
    place(versionLabel, 91, 44, 208, 20)
    place(updates.action, 298, 16, 205, 33)
    place(updates.releaseLink, 303, 49, 194, 22)
    place(updates.message, 28, 76, 468, 36)
    NotificationCenter.default.addObserver(
      updates, selector: #selector(SettingsUpdates.cancel), name: NSWindow.willCloseNotification,
      object: self)

    offset += 40  // Update message
    label("language", 88, 245)
    languages.target = self
    languages.action = #selector(selectLanguage(_:))
    for language in AppLanguage.allCases {
      languages.addItem(withTitle: language.displayName)
      languages.lastItem?.representedObject = language.rawValue
    }
    place(languages, 282, 81, 220, 32)
    place(login.toggle, 26, 119, 158, 22)
    place(login.message, 187, 121, 110, 19)
    place(login.settings, 298, 113, 205, 33)
    offset += 32  // Login item
    separator(124)

    label("permissions", 140, heading: true)
    label("accessibility", 175, 156)
    label("finderAccess", 209, 156)
    for (field, id, top) in [
      (accessStatus, "accessStatus", 175), (finderStatus, "finderStatus", 209),
    ] {
      field.identifier = NSUserInterfaceItemIdentifier(id)
      field.font = .systemFont(ofSize: 12)
      place(field, 187, CGFloat(top), 112, 19)
    }
    for button in [access, finder, fullDisk, remove] { button.bezelStyle = .rounded }
    action(access, "accessibility", #selector(openAccessibility))
    action(finder, "finderAccess", #selector(checkFinder))
    place(access, 298, 167, 205, 33)
    place(finder, 298, 201, 205, 33)
    hint("permissionsHint", 239)
    label("fullDisk", 285, 262)
    action(fullDisk, "fullDisk", #selector(openFullDisk))
    place(fullDisk, 298, 277, 205, 33)
    hint("fullDiskHint", 314)
    separator(350)

    label("preview", 366, heading: true)
    action(allVideos, "all", #selector(toggleAll(_:)))
    place(allVideos, 26, 392, 472, 22)
    hint("previewHint", 417)
    separator(454)

    label("thumbnails", 469, heading: true)
    action(thumbnails, "fill", #selector(toggleThumbnails(_:)))
    place(thumbnails, 26, 495, 472, 22)
    thumbnailHint.identifier = NSUserInterfaceItemIdentifier("thumbnailMessage")
    thumbnailHint.font = .systemFont(ofSize: 12)
    thumbnailHint.maximumNumberOfLines = 2
    place(thumbnailHint, 28, 519, 468, 36)
    action(retry, "retryThumbnails", #selector(retryThumbnails))
    retry.bezelStyle = .rounded
    place(retry, 393, 550, 108, 32)
    action(remove, "undo", #selector(confirmRemoval))
    place(remove, 21, 550, 320, 32)
    initialFirstResponder = languages
    refresh()
    center()
    NotificationCenter.default.addObserver(
      self, selector: #selector(refreshAccess), name: NSApplication.didBecomeActiveNotification,
      object: NSApp)
    NotificationCenter.default.addObserver(
      self, selector: #selector(refreshAccess), name: NSWindow.didBecomeKeyNotification,
      object: self)
  }

  func refresh() {
    title = tr("settingsTitle")
    updates.refresh()
    let info = Bundle.main.infoDictionary
    versionLabel.stringValue = String(
      format: tr("version"), info?["CFBundleShortVersionString"] as? String ?? "–",
      info?["CFBundleVersion"] as? String ?? "–")
    for (label, key) in labels { label.stringValue = tr(key) }
    languages.setAccessibilityLabel(tr("language"))
    languages.item(at: 0)?.title = AppLanguage.system.displayName
    languages.selectItem(
      at: languages.indexOfItem(withRepresentedObject: AppLanguage.current.rawValue))
    allVideos.title = tr("all")
    thumbnails.title = tr("fill")
    remove.title = tr("undo") + "…"
    remove.sizeToFit()
    access.title = tr("openAccessibility")
    fullDisk.title = tr("openFullDisk")
    fullDisk.toolTip = tr("manualFullDisk")
    fullDisk.setAccessibilityLabel(tr("fullDisk") + ": " + tr("openFullDisk"))
    fullDisk.setAccessibilityHelp(tr("fullDiskHint"))
    refreshPreferences()
    refreshAccess()
  }

  func refreshPreferences() {
    allVideos.state = owner.allVideos ? .on : .off
    thumbnails.state = owner.covers.enabled ? .on : .off
    thumbnails.isEnabled = !owner.covers.restoring
    remove.isEnabled = !owner.covers.restoring
    let reason = owner.covers.pauseReason
    thumbnailHint.stringValue = tr(reason?.rawValue ?? "thumbnailHint")
    thumbnailHint.textColor = reason == nil ? .secondaryLabelColor : .labelColor
    retry.title = tr("retry")
    retry.isHidden = reason == nil
    retry.isEnabled = reason != nil && !owner.covers.restoring
    retry.setAccessibilityHelp(thumbnailHint.stringValue)
    thumbnails.setAccessibilityHelp(thumbnailHint.stringValue)
  }

  @objc func refreshAccess() {
    login.refresh()
    let granted = trusted()
    accessStatus.stringValue = tr(granted ? "authorized" : "denied")
    accessStatus.textColor = granted ? .systemGreen : .secondaryLabelColor
    accessStatus.setAccessibilityLabel(tr("accessibility") + ": " + accessStatus.stringValue)
    finderStatus.stringValue = tr(owner.finderAccess.rawValue)
    finderStatus.textColor = owner.finderAccess == .allowed ? .systemGreen : .secondaryLabelColor
    finderStatus.setAccessibilityLabel(tr("finderAccess") + ": " + finderStatus.stringValue)
    finder.title = tr(owner.finderAccess == .denied ? "openAutomation" : "check")
    if granted { owner.setupTap() }
  }

  private func openPrivacyPane(_ anchor: String) {
    guard
      let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + anchor),
      openPane(url)
    else {
      let alert = NSAlert()
      alert.messageText = tr("openPaneFailed")
      switch anchor {
      case "AllFiles": alert.informativeText = tr("manualFullDisk")
      case "Automation": alert.informativeText = tr("manualAutomation")
      default: alert.informativeText = tr("manualAccessibility")
      }
      alert.beginSheetModal(for: self)
      return
    }
  }

  @objc private func openAccessibility() { openPrivacyPane("Accessibility") }

  // The Settings anchor is Privacy_AllFiles, not the TCC service name.
  // An unknown anchor can open the parent pane while open() still returns true.
  @objc private func openFullDisk() { openPrivacyPane("AllFiles") }

  @objc private func checkFinder() {
    if owner.finderAccess == .denied {
      openPrivacyPane("Automation")
      owner.finderAccess = .unknown
    } else {
      owner.checkFinderAccess()
    }
    refreshAccess()
  }

  @objc private func toggleAll(_ sender: NSButton) { owner.allVideos = sender.state == .on }

  @objc private func toggleThumbnails(_ sender: NSButton) {
    owner.covers.setGenerationEnabled(sender.state == .on)
    refreshPreferences()
  }

  @objc private func retryThumbnails() {
    owner.covers.retryGeneration()
  }

  @objc private func confirmRemoval() {
    guard !owner.covers.restoring else { return }
    let alert = NSAlert()
    alert.messageText = tr("confirmUndo")
    alert.informativeText = tr("undoHint")
    alert.addButton(withTitle: tr("cancel"))
    let confirm = alert.addButton(withTitle: tr("remove"))
    confirm.hasDestructiveAction = true
    alert.beginSheetModal(for: self) { [weak self] response in
      guard response == .alertSecondButtonReturn else { return }
      self?.owner.covers.removeCovers()
    }
  }

  @objc private func selectLanguage(_ sender: NSPopUpButton) {
    guard let raw = sender.selectedItem?.representedObject as? String,
      let language = AppLanguage(rawValue: raw), language != AppLanguage.current
    else { return }
    AppLanguage.current = language
    refresh()
    owner.refreshLanguage()
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      event.charactersIgnoringModifiers == "w"
    {
      performClose(nil)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
  override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

@MainActor
extension Controller {
  @objc func showSettings() {
    if settings == nil { settings = SettingsWindow(owner: self) }
    settings?.refresh()
    NSApp.activate(ignoringOtherApps: true)
    settings?.makeKeyAndOrderFront(nil)
  }

  func refreshThumbnailStatus() {
    settings?.refreshPreferences()
    let message = covers.pauseReason.map { tr($0.rawValue) }
    status.button?.toolTip = message ?? "QuickPlus"
    status.menu?.items.first { $0.representedObject as? String == "settings" }?.title =
      tr(message == nil ? "settings" : "settingsPaused")
  }

  func refreshLanguage() {
    for item in status.menu?.items ?? [] {
      if let key = item.representedObject as? String { item.title = tr(key) }
    }
    refreshThumbnailStatus()
    for (button, key) in localizedButtons {
      let hint = tr(key)
      button.toolTip = hint
      button.setAccessibilityLabel(hint)
    }
    refreshPlaybackError()
    if let file {
      updateOpenButton(file)
      arrange()
    }
  }
}
