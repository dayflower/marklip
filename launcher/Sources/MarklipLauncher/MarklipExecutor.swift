import Foundation

/// Executes marklip commands.
///
/// The marklip CLI ships inside the app bundle, next to the launcher executable
/// in Contents/MacOS, and that copy is preferred: a GUI app launched from Finder
/// or a LaunchAgent inherits a minimal PATH, so looking the command up there is
/// unreliable. Development builds run straight from .build/debug with no bundle
/// around them, which is what the PATH fallback is for.
///
/// Note: marklip is invoked with the --notify flag and handles its own
/// success/failure notifications. This executor only notifies when the command
/// cannot be found or fails to spawn.
class MarklipExecutor {
  private let notificationManager: NotificationManager

  // Cache the resolved executable (lazy evaluation)
  private var cachedMarklipURL: URL?
  private var lookupAttempted = false

  init(notificationManager: NotificationManager) {
    self.notificationManager = notificationManager
  }

  /// Locate the marklip executable, preferring the bundled copy (cached after
  /// the first lookup)
  func resolveMarklipURL() -> URL? {
    // Return cached result if already attempted
    if lookupAttempted {
      return cachedMarklipURL
    }

    lookupAttempted = true
    cachedMarklipURL = bundledMarklipURL() ?? marklipURLFromPath()
    return cachedMarklipURL
  }

  /// Execute a marklip command (marklip handles clipboard I/O directly)
  func executeCommand(_ subcommand: String) {
    guard let marklipURL = resolveMarklipURL() else {
      notificationManager.showError("marklip executable not found in the app bundle or on PATH.")
      return
    }

    // Note: The --notify flag tells marklip to send its own notifications
    // for success/failure. This executor only notifies on command-not-found
    // or process-level execution failures.
    let process = Process()
    process.executableURL = marklipURL
    process.arguments = ["--notify", subcommand]

    do {
      try process.run()
      process.waitUntilExit()
      // marklip handles all conversion notifications via --notify flag
    } catch {
      // Only notify on process-level failures (e.g., executable not found, permission denied)
      notificationManager.showError("Failed to execute marklip: \(error.localizedDescription)")
    }
  }

  /// Invalidate the cached executable (useful for testing or when the marklip
  /// installation changes)
  func invalidateCache() {
    cachedMarklipURL = nil
    lookupAttempted = false
  }

  // MARK: - Lookup

  /// The copy embedded in the app bundle, alongside the launcher executable
  private func bundledMarklipURL() -> URL? {
    guard let executableDir = Bundle.main.executableURL?.deletingLastPathComponent() else {
      return nil
    }

    let url = executableDir.appendingPathComponent(Constants.marklipCommand)
    return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
  }

  /// Fallback for unbundled development builds: whatever is on PATH
  private func marklipURLFromPath() -> URL? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
    process.arguments = [Constants.marklipCommand]

    let pipe = Pipe()
    process.standardOutput = pipe

    do {
      try process.run()
      process.waitUntilExit()

      guard process.terminationStatus == 0 else {
        return nil
      }

      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      guard
        let path = String(data: data, encoding: .utf8)?.trimmingCharacters(
          in: .whitespacesAndNewlines),
        !path.isEmpty
      else {
        return nil
      }
      return URL(fileURLWithPath: path)
    } catch {
      return nil
    }
  }
}
