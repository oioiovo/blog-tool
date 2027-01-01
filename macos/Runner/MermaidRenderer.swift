import Cocoa
import WebKit

/// One offscreen, non-persistent WebKit instance. Only bundled code runs here.
final class MermaidRenderer: NSObject, WKNavigationDelegate {
  typealias Reply = (Result<Data, Error>) -> Void
  private struct Job {
    let source: String
    let svg: Bool
    let dark: Bool
    let reply: Reply
  }
  private let assets: URL
  private var view: WKWebView?
  private var pending: [Job] = []
  private var current: Job?
  private var timer: Timer?
  private var generation = 0

  init(assets: URL) {
    self.assets = assets
  }

  func render(_ source: String, dark: Bool, svg: Bool = false, reply: @escaping Reply) {
    pending.append(Job(source: source, svg: svg, dark: dark, reply: reply))
    next()
  }

  private func next() {
    guard current == nil, !pending.isEmpty else { return }
    current = pending.removeFirst()
    generation += 1
    timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
      self?.view = nil
      self?.finish(.failure(URLError(.timedOut)))
    }
    if view != nil {
      draw()
      return
    }
    do {
      let config = WKWebViewConfiguration()
      config.websiteDataStore = .nonPersistent()
      for file in ["mermaid.min.js", "render.js"] {
        let script = try String(contentsOf: assets.appendingPathComponent(file), encoding: .utf8)
        config.userContentController.addUserScript(WKUserScript(
          source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
      }
      let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1600, height: 800), configuration: config)
      view = web
      web.navigationDelegate = self
      web.loadHTMLString("""
        <!doctype html><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:">
        <style>body{margin:0;font-family:system-ui,sans-serif}svg{display:block}</style>
        <body><div id="chart"></div></body>
        """, baseURL: nil)
    } catch {
      finish(.failure(error))
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    if view === webView { draw() }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    guard view === webView else { return }
    view = nil
    finish(.failure(URLError(.networkConnectionLost)))
  }

  private func draw() {
    guard let job = current, let web = view else { return }
    let ticket = generation
    web.callAsyncJavaScript(job.svg ? "return await drawSvg(source)" : "return await drawChart(source, dark)",
      arguments: ["source": job.source, "dark": job.dark], in: nil, in: .page
    ) { [weak self] result in
      guard let self = self, self.generation == ticket, self.view === web else { return }
      do {
        let value = try result.get()
        guard let size = value as? [NSNumber], size.count == 2 else {
          throw NSError(domain: "Mermaid", code: 1, userInfo: [
            NSLocalizedDescriptionKey: value as? String ?? "图表尺寸无效"])
        }
        let width = CGFloat(size[0].doubleValue)
        let height = CGFloat(size[1].doubleValue)
        web.setFrameSize(NSSize(width: width, height: height))
        let options = WKSnapshotConfiguration()
        options.snapshotWidth = NSNumber(value: min(1600, Double(width * 1.5), Double(width / height * 2400)))
        web.takeSnapshot(with: options) { [weak self] image, error in
          guard let self = self, self.generation == ticket, self.view === web else { return }
          guard let data = image?.tiffRepresentation,
                let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else {
            self.finish(.failure(error ?? URLError(.cannotDecodeContentData)))
            return
          }
          self.finish(.success(png))
        }
      } catch {
        self.finish(.failure(error))
      }
    }
  }

  private func finish(_ result: Result<Data, Error>) {
    timer?.invalidate()
    let job = current
    current = nil
    job?.reply(result)
    next()
  }
}
