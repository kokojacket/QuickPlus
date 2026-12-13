import Cocoa

enum FinderAccessState: String {
  case unknown = "notChecked", allowed = "authorized", denied = "denied", unavailable = "unavailable"
}

extension Controller {
  func selectedIcon(_ pid: pid_t) -> CGPoint? {
    func attribute(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
      var value: CFTypeRef?
      AXUIElementCopyAttributeValue(item, name as CFString, &value)
      return value
    }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.06)
    guard let focused = attribute(app, "AXFocusedUIElement") else { return nil }
    let view = focused as! AXUIElement
    guard
      let item =
        ((attribute(view, "AXSelectedChildren") ?? attribute(view, "AXSelectedRows"))
        as? [AXUIElement])?.first
    else { return nil }
    func icon(_ el: AXUIElement, depth: Int) -> AXUIElement? {
      if attribute(el, "AXRole") as? String == "AXImage" { return el }
      guard depth > 0 else { return nil }
      for child in (attribute(el, "AXChildren") as? [AXUIElement] ?? []).prefix(3) {
        if let found = icon(child, depth: depth - 1) { return found }
      }
      return nil
    }
    let source = icon(item, depth: 2) ?? item
    var point = CGPoint.zero
    var size = CGSize.zero
    guard let pos = attribute(source, "AXPosition"), let dim = attribute(source, "AXSize"),
      AXValueGetValue(pos as! AXValue, .cgPoint, &point),
      AXValueGetValue(dim as! AXValue, .cgSize, &size),
      let primary = NSScreen.screens.first
    else { return nil }
    let center = CGPoint(
      x: point.x + min(size.width / 2, 64), y: primary.frame.maxY - point.y - size.height / 2)
    return NSScreen.screens.contains(where: { $0.frame.contains(center) }) ? center : nil
  }

  func beginFollowing(_ app: NSRunningApplication, selection: URL?, native: Bool) {
    endFollowing()
    finder = app
    observedSelection = selection
    watchingNative = native
    nativeDeadline = CACurrentMediaTime() + 1.3
    let t = Timer(timeInterval: 0.065, repeats: true) { [weak self] _ in self?.followSelection() }
    followTimer = t
    RunLoop.main.add(t, forMode: .common)
  }

  func endFollowing() {
    followTimer?.invalidate()
    followTimer = nil
    evaluating?.cancel()
    evaluating = nil
    observedSelection = nil
    candidate = nil
    watchingNative = false
    window.level = .normal
    finder = nil
  }

  func nativePanel(_ pid: pid_t) -> AXUIElement? {
    let ax = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(ax, 0.25)
    guard let windows = axValue(ax, "AXWindows") as? [AXUIElement] else { return nil }
    return windows.first { axValue($0, "AXSubrole") as? String == "Quick Look" }
  }
  func nativePanelOpen(_ pid: pid_t) -> Bool { nativePanel(pid) != nil }

  func followSelection() {
    guard let app = finder, !app.isTerminated else {
      endFollowing()
      return
    }
    guard !closing && !animating && !isFull && !pending else { return }
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    let pid = app.processIdentifier
    let now = CACurrentMediaTime()
    if watchingNative {
      if now - lastFollowCheck < 0.06 { return }
      lastFollowCheck = now
      guard nativePanelOpen(pid) else {
        if now > nativeDeadline { endFollowing() }
        return
      }
      nativeDeadline = now + 0.4
    }
    guard front == pid else {
      if window.level != .normal { window.level = .normal }
      candidate = nil
      return
    }
    if !watchingNative && window.isVisible && window.level != .floating {
      window.level = .floating
      window.orderFrontRegardless()
    }
    guard let url = selectedFile(pid) ?? (watchingNative ? visibleSelection(pid) : nil),
      url != observedSelection
    else {
      candidate = nil
      return
    }
    if candidate != url {
      evaluating?.cancel()
      candidate = url
      candidateSince = now
      return
    }
    guard now - candidateSince >= 0.045 else { return }
    // Keep the candidate pending while the asynchronous probe runs. Committing
    // observedSelection early would lose A → B → A during a slow probe.
    candidateSince = .infinity
    let wasNative = watchingNative
    evaluating = Task { @MainActor in
      defer {
        if !Task.isCancelled && self.candidate == url { self.candidate = nil }
      }
      let route = await PreviewRoute.resolve(url, allVideos: self.allVideos)
      guard !Task.isCancelled, !self.closing, !self.isFull, !self.pending,
        self.finder == app, self.watchingNative == wasNative, self.candidate == url,
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
        (self.selectedFile(pid) ?? (wasNative ? visibleSelection(pid) : nil)) == url
      else { return }
      self.observedSelection = url
      if case .native = route {
        guard !wasNative else { return }
        // Supported audio always returns to Finder, including in all-videos mode.
        self.window.close()
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
          self.beginFollowing(app, selection: url, native: true)
          self.fallback(pid)
        }
        return
      }
      self.origin = self.selectedIcon(pid)
      if wasNative {
        // Keep the native panel alive until a replacement is actually ready.
        guard let panel = self.nativePanel(pid), let button = axValue(panel, "AXCloseButton"),
          AXUIElementPerformAction(button as! AXUIElement, "AXPress" as CFString) == .success
        else {
          self.endFollowing()
          return
        }
        self.watchingNative = false
        self.directSwitch = true
      }
      self.show(url, route: route)
    }
  }

  func arrow(_ event: NSEvent) {
    if let app = finder, !isFull, !app.isTerminated {
      let key = event.keyCode
      NSApp.yieldActivation(to: app)
      app.activate(options: [])
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) { [weak self] in
        guard self?.finder == app, !app.isTerminated else { return }
        self?.postKey(key, to: app.processIdentifier)
      }
    } else {
      step([123, 126].contains(event.keyCode) ? -1 : 1)
    }
  }
  func step(_ direction: Int) {
    guard !closing, !animating, let current = file,
      let files = try? FileManager.default.contentsOfDirectory(
        at: current.deletingLastPathComponent(), includingPropertiesForKeys: nil,
        options: .skipsHiddenFiles)
    else { return }
    let audio = Audio().accepts(current)
    let siblings = files.filter {
      !$0.hasDirectoryPath && (audio ? Audio().accepts($0) : Video().accepts($0))
    }.sorted {
      $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
    }
    if let index = siblings.firstIndex(where: { $0.path == current.path }),
      siblings.indices.contains(index + direction)
    {
      show(siblings[index + direction])
    }
  }
  // Ask only after an explicit click. A count tests Finder automation
  // without importing the name or contents of any selected file.
  func checkFinderAccess() {
    var error: NSDictionary?
    _ = NSAppleScript(source: "tell application \"Finder\" to count selection")?
      .executeAndReturnError(&error)
    updateFinderAccess(error)
  }
  private func updateFinderAccess(_ error: NSDictionary?) {
    if error == nil {
      finderAccess = .allowed
    } else if error?["NSAppleScriptErrorNumber"] as? Int == -1743 {
      finderAccess = .denied
    } else {
      finderAccess = .unavailable
    }
  }
  // Finder exposes a file-reference URL on the name cell in list view.
  // Resolve the reference, never infer a path from the displayed filename.
  func selectedFile(_ pid: pid_t) -> URL? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.05)
    func read(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
      var result: CFTypeRef?
      AXUIElementCopyAttributeValue(item, name as CFString, &result)
      return result
    }
    guard let focus = read(app, "AXFocusedUIElement") else { return nil }
    let view = focus as! AXUIElement
    guard
      let items = (read(view, "AXSelectedChildren") ?? read(view, "AXSelectedRows"))
        as? [AXUIElement],
      items.count == 1
    else { return nil }
    func resolve(_ element: AXUIElement, _ depth: Int) -> URL? {
      if let reference = read(element, "AXURL") as? NSURL, reference.isFileURL,
        let url = reference.filePathURL, !url.path.hasPrefix("/.file/")
      {
        return url
      }
      guard depth > 0, let children = read(element, "AXChildren") as? [AXUIElement] else {
        return nil
      }
      for child in children.prefix(3) {
        if let url = resolve(child, depth - 1) { return url }
      }
      return nil
    }
    return resolve(items[0], 2)
  }
  func selection() -> URL? {
    let source = """
      tell application "Finder"
          set itemsPicked to selection
          if (count of itemsPicked) is not 1 then return ""
          return POSIX path of ((item 1 of itemsPicked) as alias)
      end tell
      """
    var error: NSDictionary?
    let name = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue
    updateFinderAccess(error)
    guard let name, !name.isEmpty else { return nil }
    return URL(fileURLWithPath: name)
  }
  func setupTap() {
    guard tap == nil, AXIsProcessTrusted() else { return }
    guard
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: 1 << CGEventType.keyDown.rawValue,
        callback: { _, type, event, _ in
          if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = controller.tap { CGEvent.tapEnable(tap: port, enable: true) }
          } else if controller.intercept(event) {
            return nil
          }
          return Unmanaged.passUnretained(event)
        }, userInfo: nil)
    else { return }
    tap = port
    CFRunLoopAddSource(
      CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
  }
  func intercept(_ event: CGEvent) -> Bool {
    let key = event.getIntegerValueField(.keyboardEventKeycode)
    guard key == 49 || (key == 53 && (pending || (finder != nil && file != nil))),
      event.getIntegerValueField(.eventSourceUserData) != 782451,
      event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty,
      let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.apple.finder"
    else { return false }
    if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return true }
    if pending {
      evaluating?.cancel()
      pending = false
      return true
    }
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.05)
    var focus: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(ax, kAXFocusedUIElementAttribute as CFString, &focus)
        == .success, let focus
    else { return false }
    var role: CFTypeRef?
    let element = focus as! AXUIElement
    guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success,
      let type = role as? String,
      !["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(type)
    else { return false }
    if file != nil && finder != nil {
      DispatchQueue.main.async { self.dismiss() }
      return true
    }
    pending = true
    DispatchQueue.main.async {
      if self.pending { self.route(app.processIdentifier) }
    }
    return true
  }
  func route(_ pid: pid_t) {
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
      pending = false
      return
    }
    if watchingNative && nativePanelOpen(pid) {
      endFollowing()
      fallback(pid)
      return
    }
    let direct = selectedFile(pid)
    let chosen = direct ?? selection()
    guard let target = NSRunningApplication(processIdentifier: pid) else {
      pending = false
      return
    }
    guard let url = chosen, !url.hasDirectoryPath,
      Video().accepts(url) || Audio().accepts(url)
    else {
      beginFollowing(target, selection: chosen, native: true)
      fallback(pid)
      return
    }
    evaluating?.cancel()
    evaluating = Task { @MainActor in
      let route = await PreviewRoute.resolve(url, allVideos: self.allVideos)
      guard !Task.isCancelled, self.pending else { return }
      self.pending = false
      guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
      let current = direct != nil ? self.selectedFile(pid) : self.selection()
      guard current == url else { return }
      if case .native = route {
        self.beginFollowing(target, selection: url, native: true)
        self.fallback(pid)
      } else {
        self.origin = self.selectedIcon(pid)
        self.beginFollowing(target, selection: url, native: false)
        self.show(url, route: route)
      }
    }
  }
  func fallback(_ pid: pid_t) {
    pending = false
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
    postKey(49, to: pid)
  }
  func postKey(_ key: CGKeyCode, to pid: pid_t) {
    for down in [true, false] {
      let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
      event?.flags = []
      event?.setIntegerValueField(.eventSourceUserData, value: 782451)
      event?.postToPid(pid)
    }
  }
}
