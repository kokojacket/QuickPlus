import Foundation

// One mpv instance per selection. A prepared audio instance travels from its
// worker to the UI only after it can decode, and is never shared between files.
final class PlaybackSession {
  private struct Handle: @unchecked Sendable {
    let raw: UnsafeMutableRawPointer
  }
  private static let disposal = DispatchQueue(label: "QuickPlus.player.dispose", qos: .userInitiated)
  private let handle: Handle
  let audioOnly: Bool
  var raw: UnsafeMutableRawPointer { handle.raw }

  init?(audioOnly: Bool, silent: Bool) {
    let quiet: Int32 = silent ? 1 : 0
    guard let p = audioOnly ? playerCreateAudio(quiet) : playerCreate(quiet, 1) else { return nil }
    self.audioOnly = audioOnly
    handle = Handle(raw: p)
  }

  deinit {
    // mpv_terminate_destroy waits for the demuxer and output to exit. There
    // are no outstanding readers once our last strong reference is gone.
    let retiring = handle
    Self.disposal.async { playerClose(retiring.raw) }
  }

  static func prepareAudio(_ url: URL, silent: Bool) async -> PlaybackSession? {
    guard !Task.isCancelled, let session = PlaybackSession(audioOnly: true, silent: silent),
      playFile(session.raw, url.path) >= 0
    else { return nil }
    let deadline = ContinuousClock.now + .seconds(2)
    while !Task.isCancelled, ContinuousClock.now < deadline {
      guard failed(session.raw) == 0 else { return nil }
      if audioReady(session.raw) != 0 { return session }
      try? await Task.sleep(for: .milliseconds(8))
    }
    return nil
  }
}
