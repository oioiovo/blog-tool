// Match the site's base theme, including sequence-specific colors.
async function drawChart(source, dark) {
  const fg = dark ? '#e4e8ed' : '#171f2e'
  const bg = dark ? '#11161f' : '#f5f7f9'
  const card = dark ? '#19202a' : '#fbfcfd'
  const fill = dark ? '#202731' : '#e7ecf0'
  const border = dark ? '#363e49' : '#d9dfe5'
  const line = dark ? '#969fab' : '#5c646f'
  const accent = '#fac463'
  const chart = document.getElementById('chart')
  document.body.style.background = card
  chart.replaceChildren()
  try {
    mermaid.initialize({
      startOnLoad: false, securityLevel: 'strict', suppressErrorRendering: true,
      theme: 'base', fontFamily: 'system-ui, sans-serif',
      themeVariables: {
        fontSize: '14px', background: card, primaryColor: fill, primaryTextColor: fg,
        primaryBorderColor: border, secondaryColor: fill, secondaryTextColor: fg,
        secondaryBorderColor: border, tertiaryColor: accent, tertiaryTextColor: fg,
        tertiaryBorderColor: border, mainBkg: fill, nodeBorder: border, nodeTextColor: fg,
        textColor: fg, lineColor: line, clusterBkg: bg, clusterBorder: border,
        edgeLabelBackground: card, titleColor: fg, actorBkg: fill, actorBorder: border,
        actorTextColor: fg, actorLineColor: border, signalColor: line, signalTextColor: fg,
        labelBoxBkgColor: fill, labelBoxBorderColor: border, labelTextColor: fg,
        loopTextColor: fg, noteBkgColor: accent, noteBorderColor: border,
        noteTextColor: '#171f2e', activationBkgColor: fill, activationBorderColor: border,
        sequenceNumberColor: fg
      },
      flowchart: { useMaxWidth: true, htmlLabels: true, curve: 'basis', padding: 12, nodeSpacing: 40, rankSpacing: 40 },
      sequence: { useMaxWidth: true, mirrorActors: false, messageAlign: 'center', actorMargin: 48, boxMargin: 8 }
    })
    const { svg } = await mermaid.render('diagram', source, chart)
    chart.innerHTML = svg
    const node = chart.querySelector('svg')
    const { width, height } = node.viewBox.baseVal
    if (!(width > 0 && height > 0)) return '图表尺寸无效'
    const scale = Math.min(1600 / width, 3000 / height, 1)
    const w = Math.ceil(width * scale)
    const h = Math.ceil(height * scale)
    node.style.cssText = 'max-width:none;width:' + w + 'px;height:' + h + 'px'
    await document.fonts.ready
    return [w, h]
  } catch (error) {
    return String(error.message || error).slice(0, 500)
  }
}

// Keep repository SVGs in an image context: no inline DOM, scripts or external fetches.
async function drawSvg(source) {
  const image = new Image()
  image.src = 'data:image/svg+xml;base64,' + source
  await image.decode()
  const w = image.naturalWidth
  const h = image.naturalHeight
  if (!w || !h) return 'SVG 尺寸无效'
  const scale = Math.min(1600 / w, 3000 / h, 1)
  image.width = Math.ceil(w * scale)
  image.height = Math.ceil(h * scale)
  image.style.display = 'block'
  document.body.style.background = '#ffffff'
  document.getElementById('chart').replaceChildren(image)
  return [image.width, image.height]
}
