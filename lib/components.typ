// Reusable dual-target (HTML + PDF) Typst components.

#import "@preview/cetz:0.4.0"
#import "@preview/fletcher:0.5.8"
#import "theme.typ": is-html, theme

#let _div-frame(content, attrs: (:)) = html.elem("div", html.frame(content), attrs: attrs)
#let _span-frame(content, attrs: (:)) = html.elem("span", html.frame(content), attrs: attrs)

/// Universal escape hatch: renders `body` via Typst's paged layout into an inline SVG
/// in HTML export, and passes it straight through in PDF export.
/// Use `invert: true` for third-party light-only widgets (e.g. showybox).
#let frame(body, block: true, class: "", fix-color: true, invert: false) = context {
  if target() == "html" {
    let classes = (
      if class != "" { class },
      if block { "frame-block" } else { "frame-inline" },
      if invert { "frame-invert" },
    ).filter(c => c != none).join(" ")

    let render = if block { _div-frame } else { _span-frame }
    set text(fill: theme.fg) if fix-color and not invert
    render(attrs: ("class": classes), body)
  } else {
    body
  }
}

/// Curried version of `frame` suitable for `#show` rules (backwards-compatible with `polyfill-html`).
#let polyfill-html(block: true, class: "", fix-color: true, invert: false) = it => {
  frame(it, block: block, class: class, fix-color: fix-color, invert: invert)
}

/// Highlighted inline/display box (works in both math and prose).
#let boxed(body) = block(
  stroke: theme.fg,
  inset: 0.8em,
  radius: 2pt,
  body,
)

/// Callout / theorem / problem block that renders natively in both HTML and PDF.
#let callout(body, title: none) = context {
  if target() == "html" {
    html.elem(
      "div",
      {
        if title != none {
          html.elem("div", title, attrs: ("class": "callout-title"))
        }
        body
      },
      attrs: ("class": "callout"),
    )
  } else {
    block(
      fill: theme.surface,
      stroke: (left: 2.5pt + theme.accent.darken(25%)),
      inset: (x: 1.1em, y: 0.9em),
      radius: (right: 3pt),
      width: 100%,
      {
        if title != none {
          block(below: 0.6em, text(weight: 600, title))
        }
        body
      },
    )
  }
}

/// Backwards-compatible alias for `callout`.
#let boxed-content = callout

/// Dual-target CeTZ canvas wrapper.
#let canvas(body, ..args) = context {
  if target() == "html" {
    _div-frame(
      {
        set text(theme.fg)
        cetz.canvas(
          {
            cetz.draw.set-style(stroke: (paint: theme.fg))
          }
            + body,
          ..args,
        )
      },
      attrs: ("class": "frame-block"),
    )
  } else {
    cetz.canvas(
      {
        cetz.draw.set-style(stroke: (paint: black))
      }
        + body,
      ..args,
    )
  }
}

#let _stroke-with(stroke, paint) = {
  if type(stroke) == std.stroke {} else if stroke != none {
    stroke = std.stroke(stroke)
  } else {
    stroke = std.stroke()
  }
  std.stroke(
    paint: paint,
    thickness: stroke.thickness,
    dash: stroke.dash,
    cap: stroke.cap,
    join: stroke.join,
    miter-limit: stroke.miter-limit,
  )
}

/// Dual-target Fletcher diagram wrapper.
#let diagram(recolor: true, ..args) = context {
  if target() == "html" {
    _div-frame(
      {
        set text(fill: theme.fg) if recolor
        let node-stroke = args.at("node-stroke", default: none)
        let edge-stroke = args.at("edge-stroke", default: none)
        let d = (
          node-stroke: if node-stroke == none { theme.fg + 0pt } else { _stroke-with(node-stroke, theme.fg) },
          edge-stroke: _stroke-with(edge-stroke, theme.fg),
        )
        if recolor {
          fletcher.diagram(..args, ..d)
        } else {
          fletcher.diagram(..args)
        }
      },
      attrs: ("class": "frame-block"),
    )
  } else {
    fletcher.diagram(..args)
  }
}

/// Horizontal scroll container for wide diagrams or code blocks in HTML.
#let hscroll(body) = context {
  if target() == "html" {
    html.elem("div", body, attrs: ("class": "scroll-x"))
  } else {
    body
  }
}

/// Enables equation numbering for a block.
#let numbered(body) = {
  set math.equation(numbering: "(1)")
  body
}

/// Scoped CSS wrapper for rare per-element HTML layout overrides.
#let custom-css(body, raw-style) = context {
  if target() == "html" {
    let classname = "css-" + str(counter("mycss").get().first())
    counter("mycss").step()
    let css = "." + classname + " {\n" + raw-style + "\n}\n"
    html.elem("div", body + html.elem("style", css), attrs: ("class": classname))
  } else {
    body
  }
}
