import Cocoa

enum ThumbnailPause: String {
  case folder = "pauseFolder"
  case save = "pauseSave"
  case space = "pauseSpace"
  case untracked = "pauseUntracked"

  static func storageError(_ error: Error, fallback: Self) -> Self {
    let failure = error as NSError
    if (failure.domain == NSCocoaErrorDomain && failure.code == NSFileWriteOutOfSpaceError)
      || (failure.domain == NSPOSIXErrorDomain && failure.code == Int(ENOSPC))
    { return .space }
    return fallback
  }
}

@MainActor
final class Covers: NSObject {
  private let setting = "coversDisabled"
  private let pauseKey = "thumbnailPauseReason"
  private(set) var enabled: Bool
  private(set) var pauseReason: ThumbnailPause?
  private var canGenerate: Bool { enabled && pauseReason == nil && !restoring }
  var onChange: (() -> Void)?
  private var scanning = false
  private var active = Set<URL>()
  private let decoder = DispatchQueue(label: "QuickPlus.cover.decode", qos: .utility)
  private(set) var restoring = false
  private var timer: Timer?
  private var checked = [URL: Date]()
  private var previous = [URL]()
  private var generation = 0
  private let queue = DispatchQueue(label: "QuickPlus.visible", qos: .utility)
  private let ledger: URL

  init(ledger: URL? = nil) {
    self.ledger = ledger ?? FileManager.default.urls(
      for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("QuickPlus/Icons")
    let defaults = UserDefaults.standard
    enabled = !defaults.bool(forKey: setting)
    if enabled, let saved = defaults.string(forKey: pauseKey) {
      pauseReason = ThumbnailPause(rawValue: saved) ?? .save
    }
    super.init()
  }

  func start() {
    timer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.scan() }
    }
  }
  private func setEnabled(_ on: Bool) {
    enabled = on
    UserDefaults.standard.set(!on, forKey: setting)
    setPause(nil)
  }

  // A recoverable failure is not a change to the user's checkbox. Keep
  // pending tasks invalid and remember the pause across launches until retry.
  private func setPause(_ reason: ThumbnailPause?) {
    pauseReason = reason
    UserDefaults.standard.set(reason?.rawValue, forKey: pauseKey)
    generation += 1
    previous = []
    checked.removeAll()
    onChange?()
  }
  func setGenerationEnabled(_ value: Bool) {
    guard !restoring, value != enabled else { return }
    setEnabled(value)
  }
  private func prepareLedger() throws {
    try FileManager.default.createDirectory(
      at: ledger, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  }

  func retryGeneration() {
    guard enabled, !restoring, pauseReason != nil else { return }
    // Do not touch the user's videos to test access. Exercise the same atomic
    // write in our own directory before resuming the normal Finder scans.
    do { try prepareLedger() }
    catch {
      setPause(.storageError(error, fallback: .folder))
      return
    }
    let probe = ledger.appendingPathComponent(".test-" + UUID().uuidString)
    do {
      try Data("{}".utf8).write(to: probe, options: .atomic)
      try FileManager.default.removeItem(at: probe)
      setPause(nil)
    } catch {
      setPause(.storageError(error, fallback: .save))
    }
  }

  private func record(_ key: String) -> URL { ledger.appendingPathComponent(key + ".json") }
  private func readRecord(_ file: URL) -> GeneratedIcon? {
    guard let data = try? Data(contentsOf: file) else { return nil }
    return try? JSONDecoder().decode(GeneratedIcon.self, from: data)
  }
  private func valid(_ pid: pid_t, _ epoch: Int) -> Bool {
    canGenerate && generation == epoch
      && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
      && !controller.window.isVisible && !controller.pending && !controller.watchingNative
  }
  private func scan() {
    guard !scanning, canGenerate, AXIsProcessTrusted(),
      let app = NSWorkspace.shared.frontmostApplication,
      app.bundleIdentifier == "com.apple.finder", valid(app.processIdentifier, generation)
    else { return }
    let pid = app.processIdentifier
    let epoch = generation
    scanning = true
    queue.async { [weak self] in
      let urls = visibleVideos(pid)
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.scanning = false
        guard self.valid(pid, epoch) else { return }
        if urls != self.previous {
          self.previous = urls
          self.checked = self.checked.filter { urls.contains($0.key) }
        }
        self.next(pid, epoch)
      }
    }
  }
  // Quick Look requests mostly wait for providers. Overlap these waits, but
  // allow only one decoder and one icon write at a time.
  private func next(_ pid: pid_t, _ epoch: Int) {
    guard valid(pid, epoch) else { return }
    for url in previous {
      if active.count >= 8 { break }
      guard !active.contains(url), (checked[url] ?? .distantPast) < Date() else { continue }
      active.insert(url)
      Task { @MainActor in
        await fill(url, pid, epoch)
        active.remove(url)
        // Only debounce a completed visit. Switching apps or starting a
        // preview interrupts the probe; retry on the next valid Finder scan.
        if valid(pid, epoch), previous.contains(url) {
          checked[url] = Date().addingTimeInterval(45)
        }
        next(pid, epoch)
      }
    }
  }

  private func fill(_ url: URL, _ pid: pid_t, _ epoch: Int) async {
    let initial = await Task.detached(priority: .utility) { () -> VideoStamp? in
      guard let stamp = VideoStamp(url), safeIconTarget(url) else { return nil }
      return stamp
    }.value
    guard let stamp = initial, valid(pid, epoch), previous.contains(url),
      await missingThumbnail(url), valid(pid, epoch), previous.contains(url)
    else { return }
    let sample: CGImage? = await withCheckedContinuation { continuation in
      decoder.async {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          visibleVideos(pid).contains(url), VideoStamp(url) == stamp, safeIconTarget(url)
        else {
          continuation.resume(returning: nil)
          return
        }
        continuation.resume(returning: sampleFrame(url))
      }
    }
    guard let sample, valid(pid, epoch), previous.contains(url),
      await missingThumbnail(url, recheck: true), valid(pid, epoch)
    else { return }
    let visible: Bool = await withCheckedContinuation { continuation in
      queue.async { continuation.resume(returning: visibleVideos(pid).contains(url)) }
    }
    guard visible, valid(pid, epoch), VideoStamp(url) == stamp, safeIconTarget(url),
      let image = makeCover(sample)
    else { return }
    saveCover(image, at: url, expected: stamp)
  }

  func saveCover(_ image: NSImage, at url: URL, expected stamp: VideoStamp) {
    guard canGenerate else { return }
    do { try prepareLedger() }
    catch {
      setPause(.storageError(error, fallback: .folder))
      return
    }
    let bookmark = try? url.bookmarkData(
      options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
    guard updateCover(image, at: url, expected: stamp) else { return }
    guard let digest = forkHash(url), !digest.isEmpty, let after = VideoStamp(url),
      after.key == stamp.key
    else {
      // Never remove an icon we can no longer identify as ours.
      setPause(.untracked)
      return
    }
    let saved = GeneratedIcon(url: url, stamp: after, digest: digest, bookmark: bookmark)
    do {
      try JSONEncoder().encode(saved).write(to: record(stamp.key), options: .atomic)
    } catch {
      let restored = forkHash(url) == digest && updateCover(nil, at: url, expected: after)
      setPause(restored ? .storageError(error, fallback: .save) : .untracked)
    }
  }

  func removeCovers() {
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
      onChange?()
      if skipped > 0 {
        let alert = NSAlert()
        alert.messageText = String(format: tr("skipped"), skipped)
        alert.informativeText = tr("kept")
        alert.runModal()
      }
    }
  }
}
