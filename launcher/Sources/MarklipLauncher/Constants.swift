import Foundation

enum Constants {
  /// Read from Info.plist, which is the single source of truth for it. Nil when
  /// running unbundled (`make debug`), where there is no Info.plist to read.
  static var bundleIdentifier: String? { Bundle.main.bundleIdentifier }
  static let applicationName = "Marklip Launcher"
  static let marklipCommand = "marklip"
}
