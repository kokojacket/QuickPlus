import CoreServices
import CryptoKit
import Foundation

enum UpdateFailure: String, Error {
  case network = "updateNetwork"
  case limited = "updateLimited"
  case release = "updateReleaseInvalid"
  case package = "updatePackageMissing"
  case checksum = "updateChecksumFailed"
  case storage = "updateStorageFailed"
  case opening = "updateOpenFailed"
}

private struct StableVersion: Comparable {
  let components: [Int]

  init(_ value: String) throws {
    let fields = value.split(separator: ".", omittingEmptySubsequences: false)
    guard fields.count == 3 else { throw UpdateFailure.release }
    components = try fields.map {
      guard let number = Int($0), number >= 0, String(number) == $0 else {
        throw UpdateFailure.release
      }
      return number
    }
  }

  static func < (lhs: Self, rhs: Self) -> Bool {
    lhs.components.lexicographicallyPrecedes(rhs.components)
  }
}

struct UpdateClient {
  static let api = URL(string: "https://api.github.com/repos/kokojacket/QuickPlus/releases/latest")!
  static let releases = "https://github.com/kokojacket/QuickPlus/releases"
  static let latestPage = URL(string: releases + "/latest")!

  struct Asset: Decodable {
    let name: String
    let size: Int
    let digest: String?
    let state: String
    let browser_download_url: String

    fileprivate func checked(tag: String, limit: Int) throws -> Download {
      let expected = "\(UpdateClient.releases)/download/\(tag)/\(name)"
      guard state == "uploaded", (1...limit).contains(size),
        browser_download_url == expected, let url = URL(string: expected)
      else { throw UpdateFailure.package }
      var hash: String?
      if let digest {
        guard digest.hasPrefix("sha256:") else { throw UpdateFailure.checksum }
        hash = try UpdateClient.hex(String(digest.dropFirst(7)))
      }
      return Download(url: url, size: size, hash: hash)
    }
  }

  private struct Release: Decodable {
    let tag_name: String
    let html_url: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]
  }

  struct Download {
    let url: URL
    let size: Int?
    let hash: String?
  }

  struct Package {
    let version: String
    let page: URL
    let image: Download
    let manifest: Download?
  }

  enum Check {
    case current(String)
    case available(Package)
  }

  typealias Fetch = (URL, Int) async throws -> Data
  private let fetch: Fetch

  init(fetch: @escaping Fetch = { try await GitHubRequest($0, limit: $1).load() }) {
    self.fetch = fetch
  }

  func check(installed: String) async throws -> Check {
    let local = try StableVersion(installed)
    let data: Data
    do {
      data = try await fetch(Self.api, 1024 * 1024)
    } catch UpdateFailure.limited {
      return try await webCheck(local: local)
    }
    try Task.checkCancellation()
    guard let info = try? JSONDecoder().decode(Release.self, from: data),
      !info.draft, !info.prerelease, info.tag_name.first == "v"
    else { throw UpdateFailure.release }
    let version = String(info.tag_name.dropFirst())
    let online = try StableVersion(version)
    let tag = info.tag_name
    guard info.html_url == "\(Self.releases)/tag/\(tag)", let page = URL(string: info.html_url)
    else { throw UpdateFailure.release }
    guard local < online else { return .current(version) }
    #if arch(arm64)
    func asset(_ name: String, limit: Int) throws -> Download? {
      let matches = info.assets.filter { $0.name == name }
      guard matches.count <= 1 else { throw UpdateFailure.package }
      return try matches.first?.checked(tag: tag, limit: limit)
    }
    guard let image = try asset("QuickPlus-\(version)-arm64.dmg", limit: 128 * 1024 * 1024)
    else { throw UpdateFailure.package }
    let manifest = try asset("SHA256SUMS.txt", limit: 64 * 1024)
    guard image.hash != nil || manifest != nil else { throw UpdateFailure.checksum }
    return .available(Package(version: version, page: page, image: image, manifest: manifest))
    #else
    throw UpdateFailure.package
    #endif
  }

  // Public API rate limits are shared by users on the same network. GitHub's
  // official /latest page redirects only to its stable release. Do not follow
  // that redirect or parse HTML: accept only the literal repository tag URL.
  private func webCheck(local: StableVersion) async throws -> Check {
    try Task.checkCancellation()
    let redirect = try await fetch(Self.latestPage, 512)
    let prefix = Self.releases + "/tag/v"
    guard let target = String(data: redirect, encoding: .utf8), target.hasPrefix(prefix),
      let page = URL(string: target)
    else { throw UpdateFailure.limited }
    let version = String(target.dropFirst(prefix.count))
    let online = try StableVersion(version)
    guard local < online else { return .current(version) }
    #if arch(arm64)
    let base = Self.releases + "/download/v" + version + "/"
    guard let image = URL(string: base + "QuickPlus-" + version + "-arm64.dmg"),
      let manifest = URL(string: base + "SHA256SUMS.txt")
    else { throw UpdateFailure.package }
    // No API metadata in this path. The release's exact, unique SHA256SUMS
    // entry is mandatory before requesting the image. Both bodies are capped.
    return .available(Package(
      version: version, page: page, image: Download(url: image, size: nil, hash: nil),
      manifest: Download(url: manifest, size: nil, hash: nil)))
    #else
    throw UpdateFailure.package
    #endif
  }

  private static func hex(_ text: String) throws -> String {
    guard text.utf8.count == 64, text.utf8.allSatisfy({
      (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
    }) else { throw UpdateFailure.checksum }
    return text.lowercased()
  }

  private static func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  private func verifiedBytes(_ download: Download, limit: Int) async throws -> Data {
    try Task.checkCancellation()
    let data = try await fetch(download.url, download.size ?? limit)
    try Task.checkCancellation()
    guard !data.isEmpty, data.count <= limit,
      download.size == nil || data.count == download.size
    else { throw UpdateFailure.checksum }
    if let hash = download.hash, Self.sha256(data) != hash { throw UpdateFailure.checksum }
    return data
  }

  // SHA-256 checks integrity against the official GitHub release. It is not a
  // publisher signature. Never execute the image or replace the running app.
  func download(_ package: Package) async throws -> URL {
    var expected = package.image.hash
    let filename = package.image.url.lastPathComponent
    if let manifest = package.manifest {
      let bytes = try await verifiedBytes(manifest, limit: 64 * 1024)
      guard let body = String(data: bytes, encoding: .utf8) else { throw UpdateFailure.checksum }
      let matches = body.split(whereSeparator: \.isNewline).compactMap { line -> String? in
        let pair = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
        guard pair.count == 2 else { return nil }
        let name = pair[1].drop(while: \.isWhitespace)
        return name == filename || name == "*" + filename ? String(pair[0]) : nil
      }
      guard matches.count == 1 else { throw UpdateFailure.checksum }
      let listed = try Self.hex(matches[0])
      guard expected == nil || expected == listed else { throw UpdateFailure.checksum }
      expected = listed
    }
    guard let expected else { throw UpdateFailure.checksum }
    let image = try await verifiedBytes(package.image, limit: 128 * 1024 * 1024)
    if package.image.hash == nil && Self.sha256(image) != expected { throw UpdateFailure.checksum }
    try Task.checkCancellation()

    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent(
      "QuickPlus-Update-" + UUID().uuidString, isDirectory: true)
    let url = folder.appendingPathComponent(filename)
    do {
      try fm.createDirectory(at: folder, withIntermediateDirectories: false,
                             attributes: [.posixPermissions: 0o700])
    } catch { throw UpdateFailure.storage }
    var complete = false
    defer { if !complete { try? fm.removeItem(at: folder) } }
    do {
      try image.write(to: url, options: .withoutOverwriting)
      let quarantine: [String: Any] = [
        kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload,
        kLSQuarantineAgentNameKey as String: "QuickPlus",
        kLSQuarantineTimeStampKey as String: Date(),
        kLSQuarantineOriginURLKey as String: package.page,
        kLSQuarantineDataURLKey as String: package.image.url,
      ]
      try (url as NSURL).setResourceValue(quarantine, forKey: .quarantinePropertiesKey)
      let saved = try URL(fileURLWithPath: url.path).resourceValues(
        forKeys: [.quarantinePropertiesKey, .fileSizeKey])
      guard saved.quarantineProperties != nil else { throw UpdateFailure.storage }
      guard saved.fileSize == image.count,
        Self.sha256(try Data(contentsOf: url, options: .mappedIfSafe)) == expected
      else { throw UpdateFailure.checksum }
    } catch let failure as UpdateFailure { throw failure }
    catch { throw UpdateFailure.storage }
    try Task.checkCancellation()
    complete = true
    return url
  }
}

// One ephemeral request per resource. The session's serial delegate queue
// enforces the byte budget even for chunked responses with no Content-Length.
final class GitHubRequest: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  let source: URL
  let limit: Int
  private var bytes = Data()
  private let result = AsyncThrowingStream<Data, Error>.makeStream()

  init(_ source: URL, limit: Int) {
    self.source = source
    self.limit = limit
  }

  static func allowedRedirect(from source: URL, to target: URL) -> Bool {
    guard source.absoluteString.hasPrefix(UpdateClient.releases + "/download/"),
      target.scheme == "https", target.host == "release-assets.githubusercontent.com",
      target.port == nil, target.user == nil, target.password == nil, target.fragment == nil,
      target.path.hasPrefix("/github-production-release-asset/")
    else { return false }
    return true
  }

  func load() async throws -> Data {
    try Task.checkCancellation()
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = 20
    config.timeoutIntervalForResource = 180
    let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url: source)
    request.setValue("QuickPlus", forHTTPHeaderField: "User-Agent")
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    if source == UpdateClient.latestPage { request.httpMethod = "HEAD" }
    if source == UpdateClient.api {
      request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    }
    session.dataTask(with: request).resume()
    for try await value in result.stream {
      try Task.checkCancellation()
      return value
    }
    try Task.checkCancellation()
    throw UpdateFailure.network
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    if source == UpdateClient.latestPage, response.url == source, response.statusCode == 302,
      let location = response.value(forHTTPHeaderField: "Location"), location.utf8.count <= limit,
      location.hasPrefix(UpdateClient.releases + "/tag/v")
    {
      result.continuation.yield(Data(location.utf8))
      result.continuation.finish()
      completionHandler(nil)
      return
    }
    guard response.url == source, let url = request.url,
      Self.allowedRedirect(from: source, to: url)
    else { completionHandler(nil); return }
    completionHandler(request)
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    if source == UpdateClient.api, let http = response as? HTTPURLResponse,
      http.statusCode == 429 || (http.statusCode == 403 &&
        http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0")
    {
      result.continuation.finish(throwing: UpdateFailure.limited)
      completionHandler(.cancel)
      return
    }
    guard let http = response as? HTTPURLResponse, http.statusCode == 200, let url = response.url,
      url == source || Self.allowedRedirect(from: source, to: url),
      response.expectedContentLength <= Int64(limit)
    else {
      result.continuation.finish(throwing: UpdateFailure.network)
      completionHandler(.cancel)
      return
    }
    completionHandler(.allow)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard data.count <= limit - bytes.count else {
      result.continuation.finish(throwing: UpdateFailure.network)
      dataTask.cancel()
      return
    }
    bytes.append(data)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if error != nil {
      result.continuation.finish(throwing: UpdateFailure.network)
    } else {
      result.continuation.yield(bytes)
      result.continuation.finish()
    }
  }
}
