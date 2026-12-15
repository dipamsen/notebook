// Reusable dual-target (HTML + PDF) Typst components.

#import "@preview/cetz:0.4.0"
#import "@preview/fletcher:0.5.8"
#import "theme.typ": is-html, theme

#let _div-frame(content, attrs: (:)) = html.elem("div", html.frame(content), attrs: attrs)
#let _span-frame(content, attrs: (:)) = html.elem("span", html.frame(content), attrs: attrs)

/// Universal escape hatch: renders `body` via Typst's paged layout into an inline SVG
/// in HTML export, and passes it straight through in PDF export.
#let frame(body, block: true, class: "", fix-color: true) = context {
  if target() == "html" {
    let classes = (
      if class != "" { class },
      if block { "frame-block" } else { "frame-inline" },
    ).filter(c => c != none).join(" ")

    let render = if block { _div-frame } else { _span-frame }
    set text(fill: theme.fg) if fix-color
    render(attrs: ("class": classes), body)
  } else {
    body
  }
}

/// Curried version of `frame` suitable for `#show` rules (backwards-compatible with `polyfill-html`).
#let polyfill-html(block: true, class: "", fix-color: true) = it => {
  frame(it, block: block, class: class, fix-color: fix-color)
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
      stroke: 0.6pt + theme.border,
      inset: (x: 1.1em, y: 0.9em),
      radius: 3pt,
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

/// Applies a text color in both HTML and PDF exports.
#let colored(col, body) = context {
  if target() == "html" {
    html.elem("span", body, attrs: ("style": "color: " + col.to-hex()))
  } else {
    text(fill: col, body)
  }
}

#let _extract-raw-text(body) = {
  if type(body) == str {
    body
  } else if body.func() == raw {
    body.text
  } else if body.has("children") {
    let found = body.children.find(c => c.func() == raw)
    if found != none { found.text } else { "" }
  } else {
    ""
  }
}

/// Terminal / log output block with soft-wrapping, optional header title,
/// optional per-line formatter (`format: line => ...`),
/// and 1-indexed line highlighting (`highlight` for subtle accent, `error` for error tint).
#let terminal(body, title: none, highlight: (), error: (), format: line => line) = context {
  let raw-text = _extract-raw-text(body).trim("\n", repeat: false)
  let lines = raw-text.split("\n")

  if target() == "html" {
    let line-elems = for (i, line) in lines.enumerate() {
      let num = i + 1
      let cls = if num in error {
        "terminal-line terminal-error"
      } else if num in highlight {
        "terminal-line terminal-hl"
      } else {
        "terminal-line"
      }
      html.elem("span", if line == "" { " " } else { format(line) }, attrs: ("class": cls))
    }

    html.elem(
      "div",
      {
        if title != none {
          html.elem("div", title, attrs: ("class": "terminal-header"))
        }
        html.elem("pre", html.elem("code", line-elems), attrs: ("class": "terminal-body"))
      },
      attrs: ("class": "terminal"),
    )
  } else {
    block(
      fill: theme.surface,
      stroke: 0.6pt + theme.border,
      radius: 3pt,
      width: 100%,
      clip: true,
      {
        if title != none {
          block(
            width: 100%,
            inset: (x: 0.9em, y: 0.45em),
            below: 0pt,
            stroke: (bottom: 0.5pt + theme.border),
            text(size: 0.8em, fill: theme.muted, font: "DejaVu Sans Mono", title),
          )
        }
        block(
          width: 100%,
          inset: (y: 0.6em),
          for (i, line) in lines.enumerate() {
            let num = i + 1
            let bg = if num in error {
              rgb("#fee2e2")
            } else if num in highlight {
              rgb("#dcfce7")
            } else {
              none
            }
            block(
              width: 100%,
              fill: bg,
              inset: (x: 0.9em, y: 0.2em),
              above: 0pt,
              below: 0pt,
              text(size: 0.8em, font: "DejaVu Sans Mono", if line == "" { " " } else { format(line) }),
            )
          },
        )
      },
    )
  }
}

#let _shell-prompt = context {
  if target() == "html" {
    html.elem("span", "$ ", attrs: ("class": "terminal-prompt", "aria-hidden": "true"))
  } else {
    text(fill: theme.accent.darken(25%), "$ ")
  }
}

#let _format-shell(line) = {
  if line.starts-with("$ ") {
    let rest = line.slice(2)
    let comment-idx = rest.position(" #")
    if comment-idx != none {
      [#_shell-prompt#strong(rest.slice(0, comment-idx))#colored(theme.muted, rest.slice(comment-idx))]
    } else {
      [#_shell-prompt#strong(rest)]
    }
  } else if line.trim(at: start).starts-with("#") {
    colored(theme.muted, line)
  } else {
    line
  }
}

/// Shell command + output block (styles lines starting with `$ ` as commands).
#let shell = terminal.with(format: _format-shell)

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
