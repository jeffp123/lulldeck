import AppKit

/// Owns the `AppModel` so it can stop the Soloist child process when the app quits.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }
}
