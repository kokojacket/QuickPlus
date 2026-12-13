// All transport and open requests are intercepted. Never launch Finder or
// open an actual disk image, and use only the disposable test bundle domain.
import Cocoa
import CryptoKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let controller = Controller()
let domain = Bundle.main.bundleIdentifier!
precondition(domain.contains(".UpdateTest."))
let bytes = Data("not a real disk image".utf8)
let filename = "QuickPlus-0.10.0-arm64.dmg"

func check(_ passed: Bool, _ label: String) {
  guard passed else {
    print("FAILED: " + label)
    exit(1)
  }
}
func hash(_ data: Data) -> String {
  SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
func manifest(_ filename: String) -> Data {
  Data((hash(bytes) + "  " + filename + "\n").utf8)
}

struct Sample {
  var tag = "v0.10.0"
  var draft = false
  var pre = false
  var name = filename
  var origin = UpdateClient.releases
  var size = bytes.count
  var digest: String? = "sha256:" + hash(bytes)
  var list: Data? = manifest(filename)
  var duplicate = false
  var rateLimit = false

  func fetch(_ url: URL, _ limit: Int) async throws -> Data {
    if url == UpdateClient.latestPage { return Data("\(origin)/tag/\(tag)".utf8) }
    if url == UpdateClient.api {
      guard !rateLimit else { throw UpdateFailure.limited }
      func asset(_ label: String, _ length: Int, _ digest: String?) -> [String: Any] {
        var value: [String: Any] = [
          "name": label, "state": "uploaded", "size": length,
          "browser_download_url": "\(origin)/download/\(tag)/\(label)",
        ]
        value["digest"] = digest
        return value
      }
      var assets = [asset(name, size, digest)]
      if duplicate { assets.append(assets[0]) }
      if let list { assets.append(asset("SHA256SUMS.txt", list.count, "sha256:" + hash(list))) }
      return try JSONSerialization.data(withJSONObject: [
        "tag_name": tag, "draft": draft, "prerelease": pre,
        "html_url": "\(UpdateClient.releases)/tag/\(tag)", "assets": assets,
      ])
    }
    if url.lastPathComponent == "SHA256SUMS.txt", let list { return list }
    check(url.absoluteString == "\(UpdateClient.releases)/download/\(tag)/\(filename)", "download URL")
    return bytes
  }
}

func testChecks() async throws {
  func expectError(_ expected: UpdateFailure, _ modify: (inout Sample) -> Void) async {
    var sample = Sample()
    modify(&sample)
    let client = UpdateClient(fetch: sample.fetch)
    do {
      if case let .available(pkg) = try await client.check(installed: "0.9.0") {
        let url = try await client.download(pkg)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
      }
      check(false, "unexpected success for " + expected.rawValue)
    } catch {
      check(error as? UpdateFailure == expected, "expected \(expected), got \(error)")
    }
  }
  for version in ["0.10.0", "0.11.0", "1.0.0"] {
    let client = UpdateClient(fetch: Sample().fetch)
    guard case .current = try await client.check(installed: version) else {
      check(false, "downgrade or repeat"); return
    }
  }
  await expectError(.release) { $0.pre = true }
  await expectError(.release) { $0.draft = true }
  for tag in ["v0.10.0-rc1", "v0.10.0/../x", "v1.2", "v1.02.3", "v-1.2.3"] {
    await expectError(.release) { $0.tag = tag }
  }
  await expectError(.package) { $0.name = "QuickPlus-0.10.0-x86_64.dmg" }
  await expectError(.package) { $0.name = "Unrelated-arm64.dmg" }
  await expectError(.package) { $0.duplicate = true }
  await expectError(.package) { $0.size = 200 * 1024 * 1024 }
  await expectError(.package) { $0.origin = "https://example.invalid" }
  await expectError(.checksum) { $0.size -= 1 }
  await expectError(.checksum) { $0.digest = nil; $0.list = nil }
  await expectError(.checksum) { $0.digest = "md5:wrong" }
  await expectError(.checksum) { $0.digest = "sha256:" + hash(Data()) }
  await expectError(.checksum) { $0.list = manifest("other.dmg") }
  await expectError(.checksum) { $0.list = manifest(filename) + manifest(filename) }
  await expectError(.checksum) {
    $0.rateLimit = true
    $0.list = Data((hash(Data()) + "  " + filename).utf8)
  }
  await expectError(.limited) { $0.rateLimit = true; $0.origin = "https://example.invalid" }
  let src = URL(string: UpdateClient.releases + "/download/v0.10.0/" + filename)!
  let host = "release-assets.githubusercontent.com"
  let path = "/github-production-release-asset/1/z"
  for target in [
    "http://" + host + path, "https://" + host + ".invalid" + path,
    "https://user@" + host + path, "https://" + host + ":8080" + path,
    "https://" + host + "/other", "https://github.com/other/repo",
  ] {
    check(!GitHubRequest.allowedRedirect(from: src, to: URL(string: target)!), "reject redirect")
  }
  let cdn = URL(string: "https://" + host + path + "?sig=test")!
  check(GitHubRequest.allowedRedirect(from: src, to: cdn), "official release CDN")
  check(!GitHubRequest.allowedRedirect(from: UpdateClient.api, to: cdn), "no API redirect")
  for option in 0...3 {
    var sample = Sample()
    if option == 1 { sample.digest = nil }
    if option == 2 { sample.list = nil }
    if option == 3 { sample.rateLimit = true }
    let client = UpdateClient(fetch: sample.fetch)
    guard case let .available(package) = try await client.check(installed: "0.9.0") else {
      check(false, "numeric version order"); return
    }
    let saved = try await client.download(package)
    defer { try? FileManager.default.removeItem(at: saved.deletingLastPathComponent()) }
    let actual = try Data(contentsOf: saved)
    let attrs = try saved.resourceValues(forKeys: [.quarantinePropertiesKey])
    check(actual == bytes && attrs.quarantineProperties != nil, "integrity and quarantine")
  }
  print("Update checks: versions, assets, origin, digest, size, quarantine and rate limit passed")
}

@MainActor func testUI() async throws {
  controller.covers = Covers()
  var seen: [URL] = []
  var opened: [URL] = []
  var sleep = false, fail = false
  let client = UpdateClient { url, max in
    await MainActor.run { seen.append(url) }
    if await MainActor.run(body: { sleep }) { try await Task.sleep(for: .seconds(5)) }
    if await MainActor.run(body: { fail }) { throw UpdateFailure.network }
    return try await Sample().fetch(url, max)
  }
  let window = SettingsWindow(owner: controller, trusted: { false }, updateClient: client,
                              openPane: { opened.append($0); return true })
  let views = window.contentView!.subviews
  let action = views.first { $0.identifier?.rawValue == "checkForUpdates" } as! NSButton
  let page = views.first { $0.identifier?.rawValue == "releasePage" } as! NSButton
  let label = views.first { $0.identifier?.rawValue == "updateStatus" } as! NSTextField
  func click(_ b: NSButton) { check(app.sendAction(b.action!, to: b.target, from: b), "button") }
  func wait(_ name: String, _ test: () -> Bool) async throws {
    for _ in 0..<200 {
      if test() { return }
      try await Task.sleep(for: .milliseconds(10))
    }
    check(false, name + ": " + label.stringValue)
  }
  check(!window.isVisible && seen.isEmpty && opened.isEmpty, "no implicit checks")
  sleep = true
  click(action)
  try await wait("checking") { seen.count == 1 && action.title == tr("cancel") }
  click(action)
  check(action.title == tr("updateCheck") && opened.isEmpty, "cancel")
  sleep = false
  fail = true
  click(action)
  try await wait("retry") { action.title == tr("retry") }
  fail = false
  click(action)
  try await wait("found") { action.title == tr("updateDownload") }
  check(opened.isEmpty && seen.allSatisfy { $0 == UpdateClient.api }, "no automatic download")
  for language in [AppLanguage.simplifiedChinese, .english, .japanese] {
    AppLanguage.current = language
    window.refresh()
    check(action.title == tr("updateDownload") && label.stringValue.contains("0.10.0"), "language")
    check(action.intrinsicContentSize.width <= action.frame.width, "button width")
    let box = (label.stringValue as NSString).boundingRect(
      with: NSSize(width: label.frame.width - 6, height: 200), options: .usesLineFragmentOrigin,
      attributes: [.font: label.font!])
    check(box.height <= label.frame.height, "message clips in " + language.rawValue)
  }
  click(page)
  check(opened.first?.absoluteString == UpdateClient.releases + "/tag/v0.10.0", "official page")
  sleep = true
  click(action)
  try await wait("download") { seen.last?.lastPathComponent == "SHA256SUMS.txt" }
  click(action)
  check(action.title == tr("updateDownload") && opened.count == 1, "download canceled")
  sleep = false
  click(action)
  try await wait("open") { opened.count == 2 }
  let url = opened[1]
  check(url.isFileURL && url.lastPathComponent == filename, "verified file")
  try FileManager.default.removeItem(at: url.deletingLastPathComponent())
  check(!window.isVisible && action.title == tr("updateCheck"), "offscreen completion")
  UserDefaults.standard.removePersistentDomain(forName: domain)
  print("Offscreen settings: no auto-check, cancel, retry, localization, release link and open passed")
}

Task { @MainActor in
  do {
    try await testChecks()
    try await testUI()
    exit(0)
  } catch {
    print("FAILED:", error)
    exit(1)
  }
}
RunLoop.main.run()
