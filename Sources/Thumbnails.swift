import Cocoa
import CryptoKit

// Only examine the current Finder viewport. AXVisibleChildren in icon view
// includes off-screen rows, so intersect the icon bounds with the scroll area.
func visibleVideos(_ pid: pid_t) -> [URL] {
  guard let view = finderView(pid), let win = axValue(view, "AXWindow") else { return [] }
  let owner = win as! AXUIElement
  guard axValue(owner, "AXIdentifier") as? String == "FinderWindow",
    let rect = axRect(owner)
  else { return [] }
  var clip = rect
  if let parent = axValue(view, "AXParent"), let area = axRect(parent as! AXUIElement) {
    clip = clip.intersection(area)
  }
  var urls: [URL] = []
  var remaining = 240
  func collect(_ v: AXUIElement, _ depth: Int) {
    guard remaining > 0, depth < 5 else { return }
    remaining -= 1
    guard let r = axRect(v), clip.intersects(r) else { return }
    let role = axValue(v, "AXRole") as? String
    if role == "AXGroup" || role == "AXRow" || role == "AXImage" || role == "AXCell" {
      if let u = resolveFile(v), Video().accepts(u), !u.hasDirectoryPath { urls.append(u) }
      return
    }
    let children =
      (axValue(v, "AXVisibleRows") ?? axValue(v, "AXVisibleChildren") ?? axValue(v, "AXChildren"))
      as? [AXUIElement] ?? []
    for c in children {
      if remaining <= 0 { break }
      collect(c, depth + 1)
    }
  }
  collect(view, 0)
  return urls
}

struct VideoStamp: Codable, Equatable {
  let disk: Int32
  let inode: UInt64
  let bytes: Int64
  let seconds: Int
  let nanos: Int
  var key: String { "\(disk)-\(inode)" }
  init?(_ url: URL) {
    guard url.isFileURL, !url.path.contains("/Library/CloudStorage/"),
      !url.path.contains("/Library/Mobile Documents/"),
      !url.path.contains("/.Trash/"), !url.path.contains(".app/"),
      url.resolvingSymlinksInPath().path == url.path
    else { return nil }
    var st = stat()
    guard lstat(url.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG,
      st.st_nlink == 1, st.st_size > 0, st.st_flags & 0x4000_0000 == 0,
      access(url.path, R_OK | W_OK) == 0,
      let meta = try? url.resourceValues(forKeys: [
        .volumeIsLocalKey, .isUbiquitousItemKey, .isAliasFileKey, .volumeIsReadOnlyKey,
      ]),
      meta.volumeIsLocal == true, meta.isUbiquitousItem != true, meta.isAliasFile != true,
      meta.volumeIsReadOnly != true
    else { return nil }
    disk = st.st_dev
    inode = st.st_ino
    bytes = st.st_size
    seconds = st.st_mtimespec.tv_sec
    nanos = st.st_mtimespec.tv_nsec
  }
}
struct GeneratedIcon: Codable {
  let url: URL
  let stamp: VideoStamp
  let digest: String
  let bookmark: Data?
  func current() -> URL? {
    if VideoStamp(url)?.key == stamp.key { return url }
    var stale = false
    guard let bookmark,
      let moved = try? URL(
        resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil,
        bookmarkDataIsStale: &stale),
      VideoStamp(moved)?.key == stamp.key
    else { return nil }
    return moved
  }
}
func forkHash(_ url: URL) -> String? {
  let key = "com.apple.ResourceFork"
  let count = getxattr(url.path, key, nil, 0, 0, XATTR_NOFOLLOW)
  if count < 0 { return errno == ENOATTR ? "" : nil }
  guard count <= 8 * 1024 * 1024 else { return nil }
  var data = Data(count: count)
  guard
    data.withUnsafeMutableBytes({
      getxattr(url.path, key, $0.baseAddress, count, 0, XATTR_NOFOLLOW)
    }) == count
  else { return nil }
  return Data(SHA256.hash(data: data)).base64EncodedString()
}
func safeIconTarget(_ url: URL) -> Bool {
  // Only check existence here. Reading large custom icons just to skip them
  // wastes I/O. Undo still verifies the full content digest.
  guard getxattr(url.path, "com.apple.ResourceFork", nil, 0, 0, XATTR_NOFOLLOW) < 0,
    errno == ENOATTR
  else { return false }
  var info = [UInt8](repeating: 0, count: 32)
  let n = getxattr(url.path, "com.apple.FinderInfo", &info, 32, 0, XATTR_NOFOLLOW)
  return n < 0 ? errno == ENOATTR : n == 32 && info[8] & 4 == 0
}

// Each request has a private, silent libmpv instance. No media or thumbnail
// files are written during decoding.
func sampleFrame(_ url: URL) -> CGImage? {
  guard let p = playerCreate(2, 1) else { return nil }
  defer { playerClose(p) }
  guard playFile(p, url.path) >= 0 else { return nil }
  let until = CACurrentMediaTime() + 3
  var best: CGImage?
  var score = 0.0
  var attempt = 0
  var next = 0.0
  while CACurrentMediaTime() < until {
    if failed(p) != 0 { return best }
    let w = number(p, "dwidth")
    let h = number(p, "dheight")
    if w <= 0 || h <= 0 || !w.isFinite || !h.isFinite {
      drainFrame(p)
      usleep(10000)
      continue
    }
    if CACurrentMediaTime() < next {
      drainFrame(p)
      usleep(12000)
      continue
    }
    let scale = 512 / max(w, h)
    let width = max(1, Int((w * scale).rounded()))
    let height = max(1, Int((h * scale).rounded()))
    let stride = ((width + 15) / 16) * 64
    var bytes = [UInt8](repeating: 0, count: stride * height)
    guard frame(p, Int32(width), Int32(height), &bytes, 1) != 0 else { return best }
    var sum = 0.0
    var sum2 = 0.0
    var count = 0.0
    for y in Swift.stride(from: 0, to: height, by: 6) {
      for x in Swift.stride(from: 0, to: width, by: 6) {
        let i = y * stride + x * 4
        let value = Double(Int(bytes[i]) + 2 * Int(bytes[i + 1]) + Int(bytes[i + 2])) / 4
        sum += value
        sum2 += value * value
        count += 1
      }
    }
    let mean = sum / count
    let quality = (sum2 / count - mean * mean).squareRoot()
    if quality > score, let provider = CGDataProvider(data: Data(bytes) as CFData) {
      best = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
      score = quality
    }
    if mean > 24 && mean < 235 && quality > 20 { return best }
    if attempt >= 3 { return best }
    let t = number(p, "duration")
    change(p, "time-pos", t > 0 ? t * [0.12, 0.36, 0.62][attempt] : 0.5)
    attempt += 1
    next = CACurrentMediaTime() + 0.22
  }
  return best
}
func makeCover(_ frame: CGImage) -> NSImage? {
  guard
    let ctx = CGContext(
      data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  else { return nil }
  let w = CGFloat(frame.width)
  let h = CGFloat(frame.height)
  let rect = CGRect(x: (512 - w) / 2, y: (512 - h) / 2, width: w, height: h)
  ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 15, cornerHeight: 15, transform: nil))
  ctx.clip()
  ctx.draw(frame, in: rect)
  guard let img = ctx.makeImage() else { return nil }
  return NSImage(cgImage: img, size: NSSize(width: 512, height: 512))
}

// setIcon(nil) leaves an empty resource map on APFS. Only remove the empty
// map produced by this operation on a file with a matching ledger entry.
func removeEmptyMap(_ fd: Int32) {
  let name = "com.apple.ResourceFork"
  var b = [UInt8](repeating: 0, count: 286)
  guard fgetxattr(fd, name, &b, b.count, 0, 0) == 286 else { return }
  let header: [UInt8] = [0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 30]
  guard Array(b.prefix(16)) == header, b[16..<256].allSatisfy({ $0 == 0 }),
    Array(b[256..<272]) == header, Array(b[280...]) == [0, 28, 0, 30, 255, 255]
  else { return }
  _ = fremovexattr(fd, name, 0)
}
func updateCover(_ image: NSImage?, at url: URL, expected: VideoStamp) -> Bool {
  let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
  guard fd >= 0 else { return false }
  defer { close(fd) }
  var before = stat()
  var after = stat()
  guard fstat(fd, &before) == 0, before.st_ino == expected.inode, before.st_dev == expected.disk,
    VideoStamp(url) == expected, image == nil || safeIconTarget(url),
    NSWorkspace.shared.setIcon(image, forFile: url.path, options: [])
  else { return false }
  if image == nil { removeEmptyMap(fd) }
  if fstat(fd, &after) == 0, before.st_size == after.st_size {
    var dates = [after.st_atimespec, before.st_mtimespec]
    _ = futimens(fd, &dates)
  }
  return true
}
