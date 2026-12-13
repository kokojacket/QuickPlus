import AVFoundation
import Cocoa

// Finder does not expose Quick Look playback success. Treat a playable asset
// with a playable, decodable default track as native. Never decide by suffix
// alone: support for e.g. Ogg/Opus varies by OS and container.
private func nativeTrack(_ tracks: [AVAssetTrack]) async throws -> Bool {
  guard var chosen = tracks.first else { return false }
  for track in tracks {
    if try await track.load(.isEnabled) {
      chosen = track
      break
    }
  }
  let (plays, decodes) = try await chosen.load(.isPlayable, .isDecodable)
  return plays && decodes
}

struct Video {
  static let formats = Set(
    "mp4 mov m4v mkv avi webm flv ts mts m2ts mpg mpeg wmv ogv vob 3gp mxf".split(separator: " ")
      .map(String.init))
  func accepts(_ url: URL) -> Bool { Self.formats.contains(url.pathExtension.lowercased()) }

  func needsPreview(_ url: URL) async -> Bool {
    let asset = AVURLAsset(url: url)
    do {
      guard try await asset.load(.isPlayable),
        try await nativeTrack(asset.loadTracks(withMediaType: .video))
      else { return true }
      let audio = try await asset.loadTracks(withMediaType: .audio)
      if !audio.isEmpty { return try await !nativeTrack(audio) }
      // AVFoundation can omit an unsupported stream entirely (e.g. DTS in MP4).
      // Only override apparently silent video on positive, silent decoder evidence.
      guard ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) else { return false }
      return await PlaybackSession.prepareAudio(url, silent: true) != nil
    } catch { return true }
  }
}

struct Audio {
  static let formats = Set(
    ("mp3 mp2 m4a m4b aac alac flac wav wave aif aiff aifc caf au snd "
      + "oga ogg opus wma wv ape mka ac3 eac3 dts amr tak tta mpc dsf dff")
      .split(separator: " ").map(String.init))
  func accepts(_ url: URL) -> Bool { Self.formats.contains(url.pathExtension.lowercased()) }

  func isNative(_ url: URL) async -> Bool {
    let asset = AVURLAsset(url: url)
    do {
      guard try await asset.load(.isPlayable) else { return false }
      return try await nativeTrack(asset.loadTracks(withMediaType: .audio))
    } catch { return false }
  }
}

enum PreviewRoute {
  case native, video, audio(PlaybackSession)

  static func resolve(_ url: URL, allVideos: Bool, silent: Bool = false) async -> PreviewRoute {
    guard url.isFileURL, !url.hasDirectoryPath, !Task.isCancelled else { return .native }
    if Video().accepts(url) {
      if allVideos { return .video }
      return await Video().needsPreview(url) ? .video : .native
    }
    guard Audio().accepts(url), await !Audio().isNative(url),
      let prepared = await PlaybackSession.prepareAudio(url, silent: silent)
    else { return .native }
    return .audio(prepared)
  }
}
