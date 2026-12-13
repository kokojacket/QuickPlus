import Foundation
import QuickLookThumbnailing

// A generic icon is often delivered before a real thumbnail. Never treat the
// first icon alone, a cancelled request, or a permission error as a miss.
struct ThumbnailEvidence {
  private var icon = false
  private var cacheMiss = false
  private var failed = false
  private var protected = false

  mutating func observe(
    _ kind: QLThumbnailRepresentation.RepresentationType,
    result: QLThumbnailRepresentation.RepresentationType?, error: NSError?
  ) {
    if let result {
      if result == .icon { icon = true } else { protected = true }
      return
    }
    guard let error, error.domain == QLThumbnailError.errorDomain else {
      protected = true
      return
    }
    switch (kind, QLThumbnailError.Code(rawValue: error.code)) {
    case (.lowQualityThumbnail, .noCachedThumbnail): cacheMiss = true
    case (.thumbnail, .generationFailed): failed = true
    default: protected = true
    }
  }

  var stop: Bool { protected || (icon && failed && cacheMiss) }
  var missing: Bool { !protected && icon && cacheMiss }
}

@MainActor
private final class ThumbnailProbe {
  var evidence = ThumbnailEvidence()
  let request: QLThumbnailGenerator.Request
  var continuation: CheckedContinuation<Bool, Never>?

  init(url: URL, size: CGFloat, scale: CGFloat) {
    request = QLThumbnailGenerator.Request(
      fileAt: url, size: CGSize(width: size, height: size), scale: scale,
      representationTypes: .all)
    request.iconMode = true
  }

  func run(timeout: TimeInterval) async -> Bool {
    await withCheckedContinuation { continuation in
      self.continuation = continuation
      QLThumbnailGenerator.shared.generateRepresentations(for: request) {
        [weak self] image, kind, error in
        let type = image?.type
        DispatchQueue.main.async {
          guard let self, self.continuation != nil else { return }
          self.evidence.observe(kind, result: type, error: error as NSError?)
          if self.evidence.stop { self.finish() }
        }
      }
      // Some providers report an icon and a cache miss but no final callback.
      DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { self.finish() }
    }
  }

  private func finish() {
    guard let continuation else { return }
    self.continuation = nil
    QLThumbnailGenerator.shared.cancel(request)
    continuation.resume(returning: evidence.missing)
  }
}

// Use a second size after decoding to catch cached thumbnails and late results.
func missingThumbnail(_ url: URL, recheck: Bool = false) async -> Bool {
  await ThumbnailProbe(url: url, size: recheck ? 128 : 256, scale: recheck ? 1 : 2).run(
    timeout: recheck ? 0.35 : 0.85)
}
