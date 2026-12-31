import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var activeRepository: URL?
  private let bookmarkKey = "repositoryBookmark"

  private func remember(_ url: URL) throws {
    let data = try url.bookmarkData(options: .withSecurityScope,
                                   includingResourceValuesForKeys: nil, relativeTo: nil)
    UserDefaults.standard.set(data, forKey: bookmarkKey)
  }

  private func restore() -> String? {
    if let url = activeRepository { return url.path }
    guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: data,
                             options: [.withSecurityScope, .withoutUI],
                             relativeTo: nil, bookmarkDataIsStale: &stale),
          url.startAccessingSecurityScopedResource() else { return nil }
    activeRepository = url
    if stale { try? remember(url) }
    return url.path
  }

  deinit {
    activeRepository?.stopAccessingSecurityScopedResource()
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(name: "blog_admin/repository",
                                       binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "restore":
        result(self.restore())
      case "remember":
        guard let path = call.arguments as? String else { result(false); return }
        do {
          try self.remember(URL(fileURLWithPath: path, isDirectory: true))
          self.activeRepository?.stopAccessingSecurityScopedResource()
          self.activeRepository = nil
          result(self.restore() != nil)
        } catch {
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }
}
