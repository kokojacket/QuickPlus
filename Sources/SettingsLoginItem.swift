import Cocoa
import ServiceManagement

// The one-time marker records that the initial default was handled, not that
// login is enabled. Only ServiceManagement determines the checkbox state.
struct LoginItemService {
  let status: () -> SMAppService.Status
  let register: () throws -> Void
  let unregister: () throws -> Void
  let openSettings: () -> Void

  private static let defaultKey = "QuickPlusLoginItemDefaultResult"

  static let system = Self(
    status: { SMAppService.mainApp.status },
    register: { try SMAppService.mainApp.register() },
    unregister: { try SMAppService.mainApp.unregister() },
    openSettings: { SMAppService.openSystemSettingsLoginItems() })

  var defaultFailed: Bool {
    UserDefaults.standard.string(forKey: Self.defaultKey) == "failed"
  }

  func markHandled() {
    UserDefaults.standard.set("handled", forKey: Self.defaultKey)
  }

  func applyDefaultIfNeeded(at bundle: URL) {
    guard UserDefaults.standard.object(forKey: Self.defaultKey) == nil else { return }
    // Never register a mounted DMG, translocated copy, or developer build.
    let parent = bundle.resolvingSymlinksInPath().deletingLastPathComponent().path
    let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
    guard parent == "/Applications" || parent == home.appendingPathComponent("Applications").path
    else { return }

    // Record the attempt before registering. A failure or a subsequent removal
    // in macOS must not trigger another request on every launch or update.
    markHandled()
    switch status() {
    case .notRegistered, .notFound:
      do {
        try register()
      } catch {
        UserDefaults.standard.set("failed", forKey: Self.defaultKey)
      }
    case .enabled, .requiresApproval: break
    @unknown default: break
    }
  }

  var statusName: String {
    switch status() {
    case .notRegistered: return "notRegistered"
    case .enabled: return "enabled"
    case .requiresApproval: return "requiresApproval"
    case .notFound: return "notFound"
    @unknown default: return "unknown"
    }
  }
}

@MainActor
final class SettingsLoginItem: NSObject {
  let toggle = NSButton(checkboxWithTitle: "", target: nil, action: nil)
  let message = NSTextField(labelWithString: "")
  let settings = NSButton()
  private let service: LoginItemService

  init(service: LoginItemService) {
    self.service = service
    super.init()
    toggle.identifier = NSUserInterfaceItemIdentifier("launchAtLogin")
    toggle.target = self
    toggle.action = #selector(changeLoginItem)
    message.identifier = NSUserInterfaceItemIdentifier("loginStatus")
    message.font = .systemFont(ofSize: 12)
    settings.identifier = NSUserInterfaceItemIdentifier("loginItems")
    settings.bezelStyle = .rounded
    settings.target = self
    settings.action = #selector(openSettings)
  }

  func refresh(requested: Bool? = nil, error: Error? = nil) {
    let status = service.status()
    let enabled = status == .enabled
    if service.defaultFailed && (enabled || status == .requiresApproval) { service.markHandled() }
    let requested = requested ?? (service.defaultFailed ? true : nil)
    toggle.title = tr("launchAtLogin")
    toggle.state = enabled ? .on : .off
    settings.title = tr("openLoginItems")
    toggle.isEnabled = true
    message.textColor = .secondaryLabelColor
    switch status {
    case .enabled, .notRegistered, .notFound:
      if let requested, status == .notFound || requested != enabled {
        message.stringValue = tr(requested ? "loginEnableFailed" : "loginDisableFailed")
        message.textColor = .systemRed
      } else {
        message.stringValue = status == .notFound ? tr("loginUnknown") : ""
      }
    case .requiresApproval:
      message.stringValue = tr("loginApproval")
    @unknown default:
      toggle.isEnabled = false
      message.stringValue = tr("loginUnknown")
    }
    let detail = message.stringValue.isEmpty ? "" : error?.localizedDescription ?? message.stringValue
    message.toolTip = detail.isEmpty ? nil : detail
    toggle.setAccessibilityHelp(message.toolTip)
  }

  @objc private func openSettings() { service.openSettings() }

  @objc private func changeLoginItem() {
    let requested = toggle.state == .on
    service.markHandled()
    do {
      switch (service.status(), requested) {
      // A fresh bundle can report notFound. Allow an explicit registration
      // attempt, but never assume it succeeded without reading back the status.
      case (.notRegistered, true), (.notFound, true): try service.register()
      case (.enabled, false): try service.unregister()
      case (.requiresApproval, true):
        // Already registered. Only the user can grant or restore permission.
        openSettings()
      default: break
      }
      refresh(requested: requested)
    } catch {
      // The actual registration may differ from either the request or the error.
      refresh(requested: requested, error: error)
    }
  }
}
