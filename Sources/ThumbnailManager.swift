import Cocoa

@MainActor
final class Covers: NSObject {
  let setting = "coversDisabled"
  let toggle = NSMenuItem(title: "浏览时补齐视频缩略图", action: #selector(enableCovers), keyEquivalent: "")
  let undo = NSMenuItem(
    title: "停止生成并移除 QuickPlus 缩略图", action: #selector(removeCovers), keyEquivalent: "")
  private var enabled = true
  private var busy = false
  private var restoring = false
  private var timer: Timer?
  private var checked = [URL: Date]()
  private var previous = [URL]()
  private var generation = 0
  private let queue = DispatchQueue(label: "QuickPlus.visible", qos: .utility)
  private var ledger: URL {
    return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("QuickPlus/Icons")
  }
  func start(menu: NSMenu) {
    enabled = !UserDefaults.standard.bool(forKey: setting)
    menu.addItem(.separator())
    for item in [toggle, undo] {
      item.target = self
      menu.addItem(item)
    }
    toggle.state = enabled ? .on : .off
    timer = Timer.scheduledTimer(withTimeInterval: 0.85, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.scan() }
    }
  }
  private func setEnabled(_ on: Bool) {
    enabled = on
    generation += 1
    UserDefaults.standard.set(!on, forKey: setting)
    toggle.state = on ? .on : .off
    previous = []
    checked.removeAll()
  }
  @objc func enableCovers() { if !restoring { setEnabled(!enabled) } }
  private func record(_ key: String) -> URL { ledger.appendingPathComponent(key + ".json") }
  private func readRecord(_ file: URL) -> GeneratedIcon? {
    guard let data = try? Data(contentsOf: file) else { return nil }
    return try? JSONDecoder().decode(GeneratedIcon.self, from: data)
  }
  private func valid(_ pid: pid_t, _ epoch: Int) -> Bool {
    enabled && !restoring && generation == epoch
      && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
      && !controller.window.isVisible && !controller.pending && !controller.watchingNative
  }
  private func scan() {
    guard !busy, enabled, !restoring, AXIsProcessTrusted(),
      let app = NSWorkspace.shared.frontmostApplication,
      app.bundleIdentifier == "com.apple.finder", valid(app.processIdentifier, generation)
    else { return }
    let pid = app.processIdentifier
    let epoch = generation
    busy = true
    queue.async { [weak self] in
      let urls = visibleVideos(pid)
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.busy = false
        guard self.valid(pid, epoch) else { return }
        if urls != self.previous {
          self.previous = urls
          self.checked = self.checked.filter { urls.contains($0.key) }
        }
        self.next(pid, epoch)
      }
    }
  }
  private func next(_ pid: pid_t, _ epoch: Int) {
    guard !busy, valid(pid, epoch),
      let url = previous.first(where: { (checked[$0] ?? .distantPast) < Date() })
    else { return }
    busy = true
    checked[url] = Date().addingTimeInterval(45)
    let directory = ledger
    Task { @MainActor in
      defer {
        busy = false
        next(pid, epoch)
      }
      let result = await Task.detached(priority: .utility) {
        () -> (VideoStamp, CGImage?, String?)? in
        guard let stamp = VideoStamp(url), let digest = forkHash(url) else { return nil }
        let entry = directory.appendingPathComponent(stamp.key + ".json")
        if digest.isEmpty {
          guard safeIconTarget(url) else { return nil }
        } else {
          guard let bytes = try? Data(contentsOf: entry),
            let old = try? JSONDecoder().decode(GeneratedIcon.self, from: bytes),
            old.digest == digest, old.stamp != stamp
          else { return nil }
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          visibleVideos(pid).contains(url)
        else { return nil }
        let needs = await Video().needsPreview(url)
        if !needs { return digest.isEmpty ? nil : (stamp, nil, digest) }
        guard let frame = sampleFrame(url) else { return nil }
        return (stamp, frame, digest)
      }.value
      guard valid(pid, epoch), let (stamp, sample, original) = result, let original,
        visibleVideos(pid).contains(url), VideoStamp(url) == stamp,
        forkHash(url) == original, !original.isEmpty || safeIconTarget(url)
      else { return }
      let path = record(stamp.key)
      if let sample {
        guard let image = makeCover(sample) else { return }
        do {
          try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
          )
          let bookmark = try? url.bookmarkData(
            options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
          guard updateCover(image, at: url, expected: stamp) else { return }
          guard let digest = forkHash(url), !digest.isEmpty, let after = VideoStamp(url),
            after.key == stamp.key
          else { return }
          let record = GeneratedIcon(url: url, stamp: after, digest: digest, bookmark: bookmark)
          do {
            try JSONEncoder().encode(record).write(to: path, options: .atomic)
          } catch {
            if forkHash(url) == digest { _ = updateCover(nil, at: url, expected: after) }
            throw error
          }
        } catch {
          setEnabled(false)
          NSSound.beep()
        }
      } else if !original.isEmpty && updateCover(nil, at: url, expected: stamp) {
        try? FileManager.default.removeItem(at: path)
      }
    }
  }
  @objc func removeCovers() {
    guard !restoring else { return }
    restoring = true
    setEnabled(false)
    let files =
      (try? FileManager.default.contentsOfDirectory(at: ledger, includingPropertiesForKeys: nil))
      ?? []
    Task { @MainActor in
      var skipped = 0
      for entry in files where entry.pathExtension == "json" {
        guard let saved = readRecord(entry), let url = saved.current(), !saved.digest.isEmpty,
          let current = VideoStamp(url), forkHash(url) == saved.digest,
          updateCover(nil, at: url, expected: current)
        else {
          skipped += 1
          continue
        }
        try? FileManager.default.removeItem(at: entry)
        await Task.yield()
      }
      restoring = false
      if skipped > 0 {
        let alert = NSAlert()
        alert.messageText = "已跳过 \(skipped) 个文件"
        alert.informativeText = "文件无法访问或图标已更改，已保留现有图标。"
        alert.runModal()
      }
    }
  }
}
