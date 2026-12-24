import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    BackupFolderAccess.register(with: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// The App Sandbox lets Worthly into a folder the user picked only until
/// it quits. For automatic backups (lib/src/backup_folders.dart), a
/// security-scoped bookmark of the folder opens it again on later starts.
/// "bookmark" takes a picked folder's path and answers the bookmark as
/// base64, or nil. "open" takes that and answers the folder's path, ready
/// to use, or nil when it can't be opened any more.
enum BackupFolderAccess {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "io.github.rajasjoshi.worthly/folders",
      binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "bookmark":
        guard let path = call.arguments as? String else {
          result(nil)
          return
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let data = try? url.bookmarkData(
          options: [.withSecurityScope],
          includingResourceValuesForKeys: nil,
          relativeTo: nil)
        result(data?.base64EncodedString())
      case "open":
        guard let text = call.arguments as? String,
          let data = Data(base64Encoded: text)
        else {
          result(nil)
          return
        }
        var stale = false
        guard
          let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale),
          url.startAccessingSecurityScopedResource()
        else {
          result(nil)
          return
        }
        // Access stays open while Worthly runs.
        result(url.path)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
