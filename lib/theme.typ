// Target-aware theme tokens shared between HTML (dark) and PDF (print) exports.

#let site-config = json("../site.json")
#let output-format = sys.inputs.at("fmt", default: "pdf")
#let is-html = output-format == "html"

#let theme = (
  bg: if is-html { rgb(site-config.theme.bg) } else { white },
  fg: if is-html { white } else { black },
  muted: if is-html { rgb("#8b95a5") } else { luma(100) },
  accent: rgb(site-config.theme.accent),
  surface: if is-html { rgb("#12151b") } else { luma(245) },
  border: if is-html { rgb("#2a303c") } else { luma(200) },
)

/// Adapts a light-mode fill color (e.g. red, blue, purple) for dark HTML backgrounds.
#let adapt(col) = if is-html { col.darken(40%) } else { col }

/// Picks between a dark-HTML value and a print-PDF value.
#let pick(dark, light) = if is-html { dark } else { light }
