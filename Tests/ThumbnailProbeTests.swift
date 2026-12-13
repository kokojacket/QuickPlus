import Foundation
import QuickLookThumbnailing

@main
struct ThumbnailProbeTests {
  static func main() async {
    func error(_ code: QLThumbnailError.Code) -> NSError {
      NSError(domain: QLThumbnailError.errorDomain, code: code.rawValue)
    }
    var icon = ThumbnailEvidence()
    icon.observe(.icon, result: .icon, error: nil)
    precondition(!icon.missing && !icon.stop)
    var uncached = icon
    uncached.observe(.lowQualityThumbnail, result: nil, error: error(.noCachedThumbnail))
    precondition(!uncached.stop && uncached.missing)
    var failed = uncached
    failed.observe(.thumbnail, result: nil, error: error(.generationFailed))
    precondition(failed.stop && failed.missing)
    for kind in [QLThumbnailRepresentation.RepresentationType.lowQualityThumbnail, .thumbnail] {
      var existing = uncached
      existing.observe(kind, result: kind, error: nil)
      existing.observe(.thumbnail, result: nil, error: error(.generationFailed))
      precondition(existing.stop && !existing.missing)
    }
    for failure in [
      error(.requestCancelled), error(.requestInvalid),
      NSError(domain: NSCocoaErrorDomain, code: 257),
    ] {
      var unknown = uncached
      unknown.observe(.thumbnail, result: nil, error: failure)
      precondition(unknown.stop && !unknown.missing)
    }
    print("Thumbnail evidence checks passed")
    for path in CommandLine.arguments.dropFirst() {
      let url = URL(fileURLWithPath: path)
      let first = await missingThumbnail(url)
      let second = await missingThumbnail(url, recheck: true)
      print(url.lastPathComponent, first, second)
    }
  }
}
