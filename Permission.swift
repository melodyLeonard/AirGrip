import AppKit

// macOS has renamed the page that lets an app move windows and send scrolls.
enum Permission {
  static var page: String {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    if (v.majorVersion, v.minorVersion) >= (27, 3) { return "System & App Protection Override" }
    if v.majorVersion >= 27 { return "Device Control and Data Access" }
    return "Accessibility"
  }
  static func open() {
    // The old link lands on an empty page from 27.3, so open the list above it.
    let link =
      page == "Accessibility"
      ? "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
      : "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
    if let url = URL(string: link) { NSWorkspace.shared.open(url) }
  }
  // The newer pages have no list to tick, so the app has to be dragged in.
  static func reveal() {
    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
  }
}
