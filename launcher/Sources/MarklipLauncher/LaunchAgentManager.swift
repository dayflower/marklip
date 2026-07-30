import Foundation

enum LaunchAgentError: Error {
  case notRunningFromAppBundle
  case executablePathNotFound
  case launchctlLoadFailed
  case launchctlUnloadFailed
  case notRegistered

  var localizedDescription: String {
    switch self {
    case .notRunningFromAppBundle:
      "Not running from an app bundle"
    case .executablePathNotFound:
      "Could not determine executable path"
    case .launchctlLoadFailed:
      "Failed to load launch agent with launchctl"
    case .launchctlUnloadFailed:
      "Failed to unload launch agent with launchctl"
    case .notRegistered:
      "Launch agent is not registered"
    }
  }
}

/// Manages LaunchAgent registration for startup behavior
class LaunchAgentManager {
  private let notificationManager: NotificationManager
  private let launchAgentsDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/LaunchAgents")

  private var plistPath: URL? {
    Constants.bundleIdentifier.map {
      launchAgentsDir.appendingPathComponent("\($0).plist")
    }
  }

  init(notificationManager: NotificationManager) {
    self.notificationManager = notificationManager
  }

  /// Check if the launch agent is registered
  func isRegistered() -> Bool {
    guard let plistPath else {
      return false
    }
    return FileManager.default.fileExists(atPath: plistPath.path)
  }

  /// Register as startup item
  func register() {
    do {
      try performRegistration()
      notificationManager.showSuccess("Successfully registered as startup item")
    } catch {
      notificationManager.showError("Registration failed: \(error.localizedDescription)")
    }
  }

  /// Unregister as startup item
  func unregister() {
    do {
      try performUnregistration()
      notificationManager.showSuccess("Successfully unregistered as startup item")
    } catch {
      notificationManager.showError("Unregistration failed: \(error.localizedDescription)")
    }
  }

  private func performRegistration() throws {
    // The plist is named after the bundle identifier and the agent is labelled with
    // it, so both come from Info.plist. An unbundled build has neither — and
    // nothing worth registering for startup either.
    guard let bundleIdentifier = Constants.bundleIdentifier, let plistPath else {
      throw LaunchAgentError.notRunningFromAppBundle
    }

    // Get executable path
    // For App Bundle: ~/Applications/marklip-launcher.app/Contents/MacOS/marklip-launcher
    // For CLI executable (legacy): /usr/local/bin/marklip-launcher
    guard let executablePath = ProcessInfo.processInfo.arguments.first else {
      throw LaunchAgentError.executablePathNotFound
    }

    // Create LaunchAgents directory if it doesn't exist
    try FileManager.default.createDirectory(
      at: launchAgentsDir,
      withIntermediateDirectories: true,
    )

    // Create plist content
    let plistContent = """
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0">
      <dict>
          <key>Label</key>
          <string>\(bundleIdentifier)</string>
          <key>ProgramArguments</key>
          <array>
              <string>\(executablePath)</string>
          </array>
          <key>RunAtLoad</key>
          <true/>
          <key>KeepAlive</key>
          <false/>
          <key>ProcessType</key>
          <string>Interactive</string>
      </dict>
      </plist>
      """

    // Write plist file
    try plistContent.write(to: plistPath, atomically: true, encoding: .utf8)

    // Load with launchctl
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    process.arguments = ["load", plistPath.path]

    try process.run()
    process.waitUntilExit()

    if process.terminationStatus != 0 {
      // Clean up plist file if load failed
      try? FileManager.default.removeItem(at: plistPath)
      throw LaunchAgentError.launchctlLoadFailed
    }
  }

  private func performUnregistration() throws {
    guard let plistPath, isRegistered() else {
      throw LaunchAgentError.notRegistered
    }

    // Unload with launchctl
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    process.arguments = ["unload", plistPath.path]

    try process.run()
    process.waitUntilExit()

    if process.terminationStatus != 0 {
      throw LaunchAgentError.launchctlUnloadFailed
    }

    // Delete plist file
    try FileManager.default.removeItem(at: plistPath)
  }
}
