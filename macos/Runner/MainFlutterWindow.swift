import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "blog_admin/mermaid", binaryMessenger: flutterViewController.engine.binaryMessenger)
    let assets = Bundle.main.privateFrameworksURL!
      .appendingPathComponent("App.framework/Resources/flutter_assets/assets/mermaid")
    let renderer = MermaidRenderer(assets: assets)
    channel.setMethodCallHandler { call, result in
      guard ["render", "renderSvg"].contains(call.method), let args = call.arguments as? [String: Any],
            let source = args["source"] as? String, let dark = args["dark"] as? Bool else {
        result(FlutterMethodNotImplemented)
        return
      }
      renderer.render(source, dark: dark, svg: call.method == "renderSvg") { response in
        switch response {
        case .success(let data):
          result(FlutterStandardTypedData(bytes: data))
        case .failure(let error):
          result(FlutterError(code: "mermaid", message: error.localizedDescription, details: nil))
        }
      }
    }

    super.awakeFromNib()

    // AppKit persists the normal frame and adjusts it for available screens.
    let frameName = "BlogAdminMainWindow"
    setFrameUsingName(frameName)
    setFrameAutosaveName(frameName)
  }
}
