import Cocoa

// Settings owns the operation. Checking is always user-initiated, and finding
// an update never starts a download. The second click explicitly opens a DMG.
@MainActor
final class SettingsUpdates: NSObject {
  let action = NSButton()
  let releaseLink = NSButton()
  let message = NSTextField(wrappingLabelWithString: "")
  private let client: UpdateClient
  private let open: (URL) -> Bool
  private var work: Task<Void, Never>?
  private var available: UpdateClient.Package?
  private var statusKey = "updateHint"
  private var statusArgument = ""
  private var failure: UpdateFailure?

  init(client: UpdateClient, open: @escaping (URL) -> Bool) {
    self.client = client
    self.open = open
    super.init()
    action.identifier = NSUserInterfaceItemIdentifier("checkForUpdates")
    action.bezelStyle = .rounded
    action.target = self
    action.action = #selector(performUpdate)
    releaseLink.identifier = NSUserInterfaceItemIdentifier("releasePage")
    releaseLink.isBordered = false
    releaseLink.contentTintColor = .linkColor
    releaseLink.font = .systemFont(ofSize: 12)
    releaseLink.target = self
    releaseLink.action = #selector(openRelease)
    message.identifier = NSUserInterfaceItemIdentifier("updateStatus")
    message.font = .systemFont(ofSize: 12)
    message.maximumNumberOfLines = 2
    refresh()
  }

  func refresh() {
    action.title = tr(work != nil ? "cancel" :
      (available != nil ? "updateDownload" : (failure != nil ? "retry" : "updateCheck")))
    releaseLink.title = tr("updatePage")
    releaseLink.toolTip = (available?.page ?? UpdateClient.latestPage).absoluteString
    let text = tr(failure?.rawValue ?? statusKey)
    message.stringValue = statusArgument.isEmpty ? text : String(format: text, statusArgument)
    message.toolTip = message.stringValue
    message.textColor = failure == nil ? .secondaryLabelColor : .systemRed
    action.setAccessibilityHelp(message.stringValue)
  }

  @objc private func openRelease() {
    if !open(available?.page ?? UpdateClient.latestPage) {
      failure = .opening
      refresh()
    }
  }

  @objc func cancel() {
    guard let work else { return }
    work.cancel()
    self.work = nil
    failure = nil
    statusKey = available == nil ? "updateHint" : "updateFound"
    statusArgument = available?.version ?? ""
    refresh()
  }

  @objc private func performUpdate() {
    guard work == nil else { cancel(); return }
    let package = available
    failure = nil
    statusKey = package == nil ? "updateChecking" : "updateFetching"
    statusArgument = package?.version ?? ""
    work = Task { @MainActor [weak self, client] in
      do {
        if let package {
          let url = try await client.download(package)
          // If the window closed between verification and dispatch, remove
          // our unneeded temporary copy instead of mounting it.
          guard let self, !Task.isCancelled, self.open(url) else {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
            throw UpdateFailure.opening
          }
          self.available = nil
          self.statusKey = "updateOpened"
          self.statusArgument = package.version
        } else {
          let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
            as? String ?? ""
          let result = try await client.check(installed: installed)
          guard let self, !Task.isCancelled else { return }
          switch result {
          case .current(let version):
            self.statusKey = installed == version ? "updateCurrent" : "updateAhead"
            self.statusArgument = version
          case .available(let package):
            self.available = package
            self.statusKey = "updateFound"
            self.statusArgument = package.version
          }
        }
      } catch {
        guard let self, !Task.isCancelled else { return }
        self.failure = error as? UpdateFailure ?? .network
        self.statusArgument = ""
        self.available = nil
      }
      guard let self, !Task.isCancelled else { return }
      self.work = nil
      self.refresh()
    }
    refresh()
  }
}
