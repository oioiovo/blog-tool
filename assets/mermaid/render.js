let chartFonts
async function loadChartFonts() {
  const faces = [
    new FontFace('Geist', 'url(../fonts/Geist.ttf)', { weight: '100 900' }),
    new FontFace('Noto Sans SC', 'url(../fonts/NotoSansSC.ttf)', { weight: '100 900' })
  ]
  await Promise.all(faces.map(face => face.load()))
  for (const face of faces) document.fonts.add(face)
}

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
    // Mermaid measures labels before drawing the SVG.
    if (!chartFonts) chartFonts = loadChartFonts().catch(error => {
      chartFonts = null
      throw error
    })
    await chartFonts
    mermaid.initialize({
      startOnLoad: false, securityLevel: 'strict', suppressErrorRendering: true,
      theme: 'base', fontFamily: 'Geist, Noto Sans SC, sans-serif',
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
