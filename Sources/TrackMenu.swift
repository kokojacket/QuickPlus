import Cocoa

extension Controller {
  private struct TrackChoice {
    let sessionID: Int
    let subtitle: Bool
    let id: Int32
  }

  func appendTrackMenus(to menu: NSMenu) {
    guard let p = player else { return }
    let audio = NSMenu(title: tr("audioTrack"))
    let subtitles = NSMenu(title: tr("subtitles"))
    func add(_ title: String, id: Int32, selected: Bool, to parent: NSMenu) {
      let item = parent.addItem(withTitle: title, action: #selector(selectEmbeddedTrack),
                                keyEquivalent: "")
      item.representedObject = TrackChoice(sessionID: sessionID, subtitle: parent === subtitles, id: id)
      item.target = self
      item.state = selected ? .on : .off
    }
    var index: Int32 = 0
    while true {
      var sub: Int32 = 0, selected: Int32 = 0
      var title: UnsafePointer<CChar>?, language: UnsafePointer<CChar>?
      let id = playerTrack(p, index, &sub, &selected, &title, &language)
      guard id > 0 else { break }
      let labels = [title, language].compactMap { $0.flatMap { String(validatingUTF8: $0) } }
        .map { $0.components(separatedBy: .controlCharacters).joined(separator: " ") }
        .filter { !$0.isEmpty }
      let label = (["#\(id)"] + labels).joined(separator: " · ")
      add(label, id: id, selected: selected != 0, to: sub != 0 ? subtitles : audio)
      index += 1
    }
    guard audio.items.count > 1 || !subtitles.items.isEmpty else { return }
    menu.addItem(.separator())
    if !subtitles.items.isEmpty {
      add(tr("subtitlesOff"), id: 0, selected: !subtitles.items.contains { $0.state == .on },
          to: subtitles)
    }
    for submenu in [audio, subtitles] where submenu.items.count > 1 {
      let item = menu.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "")
      item.submenu = submenu
    }
  }

  @objc private func selectEmbeddedTrack(_ item: NSMenuItem) {
    guard let p = player, let choice = item.representedObject as? TrackChoice,
      choice.sessionID == sessionID
    else { return }
    _ = selectTrack(p, choice.subtitle ? 1 : 0, choice.id)
  }
}
