import AVFoundation
import Cocoa

protocol PreviewProvider {
  func accepts(_ url: URL) -> Bool
  func needsPreview(_ url: URL) async -> Bool
}
struct Video: PreviewProvider {
  let formats = Set(
    "mp4 mov m4v mkv avi webm flv ts mts m2ts mpg mpeg wmv ogv vob 3gp mxf".split(separator: " ")
      .map(String.init))
  func accepts(_ url: URL) -> Bool { formats.contains(url.pathExtension.lowercased()) }
  func needsPreview(_ url: URL) async -> Bool {
    let asset = AVURLAsset(url: url)
    do {
      guard try await asset.load(.isPlayable),
        let track = try await asset.loadTracks(withMediaType: .video).first
      else { return true }
      return try await !track.load(.isDecodable)
    } catch { return true }
  }
}
let providers: [PreviewProvider] = [Video()]
