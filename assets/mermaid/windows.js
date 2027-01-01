mermaid.initialize({ startOnLoad: false, securityLevel: 'strict' })
window.chrome.webview.addEventListener('message', async ({ data }) => {
  try {
    window.chrome.webview.postMessage('stage:rendering')
    const size = data.svg ? await drawSvg(data.source) : await drawChart(data.source, data.dark)
    if (!Array.isArray(size)) throw new Error(size)
    window.chrome.webview.postMessage('stage:rendered')
    await document.fonts.ready
    window.chrome.webview.postMessage(JSON.stringify({ width: size[0], height: size[1] }))
  } catch (e) {
    window.chrome.webview.postMessage(JSON.stringify({ error: String(e.message || e).slice(0, 500) }))
  }
})

window.blogPreviewReady = true
