// Generic, site-agnostic dual-target (HTML + PDF) blog post template.

#import "@preview/zebraw:0.6.1": zebraw-init
#import "theme.typ": is-html, output-format, site-config, theme
#import "components.typ": custom-css

#let _make-pdf-title(body, date) = {
  block(text(body, size: 2.2em, weight: 700))
  if date != none {
    block(text(date.display("[month repr:long] [day], [year]"), size: 1em, fill: luma(90)))
  }
  v(1em)
}

#let blog-post(
  title: "",
  date: none,
  description: "",
  pdf: false,
  pdf-only: false,
  hidden: false,
  image: none,
  zebraw: false,
  site: site-config,
  body,
) = {
  let meta = (
    title: title,
    date: if date != none { date.display("[year]-[month]-[day]") },
    description: description,
    pdf: pdf or pdf-only,
    html: not pdf-only,
    hidden: hidden,
    image: image,
  )

  // Fast path for tooling (`typst eval 'query(<post-meta>)' --input meta-only=true`).
  if sys.inputs.at("meta-only", default: "false") == "true" {
    return [#metadata(meta) <post-meta>]
  }

  let standalone = sys.inputs.at("standalone", default: "false") == "true"

  set enum(tight: false)
  set text(1em, hyphenate: false, region: "uk", font: "Figtree")
  set par(justify: true)

  // Native dark syntax highlighting for HTML code blocks.
  set raw(theme: "dark.tmTheme") if is-html

  // PDF page headers & footers read from site config.
  set page(
    footer: context [
      #set text(1.1em, fill: luma(100))
      #h(1fr)#counter(page).get().first()#h(1fr)
    ],
    header: context [
      #set text(luma(100))
      #link(site.url)[#site.title]
      #h(1fr)
      #title
    ],
  ) if not is-html

  show align: it => context {
    if target() == "html" {
      let x = it.at("alignment").x
      let align-class = if x == center { "center" } else if x == right { "right" } else { "left" }
      html.elem("div", it, attrs: ("class": "align-" + align-class))
    } else {
      it
    }
  }

  show quote.where(block: true): it => context {
    if target() == "html" {
      let quote-class = if it.at("attribution", default: none) != none {
        "quote-with-attribution"
      } else {
        "quote"
      }
      html.elem("div", it, attrs: ("class": quote-class))
    } else {
      it
    }
  }

  // Open external links in a new tab (HTML only). Internal links and
  // footnote anchors are left to Typst's default handling.
  show link: it => context {
    let external = type(it.dest) == str and (it.dest.starts-with("http://") or it.dest.starts-with("https://"))
    if target() == "html" and external {
      html.elem(
        "a",
        it.body,
        attrs: ("href": it.dest, "target": "_blank", "rel": "noopener noreferrer"),
      )
    } else {
      it
    }
  }

  show table: it => context {
    if target() == "html" {
      let column-gutter = it.fields().at("column-gutter")
      let row-gutter = it.fields().at("row-gutter")
      let align = it.fields().at("align")
      let align-class = if align == center { "center" } else if align == right { "right" } else { "left" }

      let clm = str(column-gutter.at(0, default: 0pt + 0%).length.to-absolute().pt())
      let row = str(row-gutter.at(0, default: 0pt + 0%).length.to-absolute().pt())

      custom-css(
        html.elem("div", it, attrs: ("class": "table-align-" + align-class)),
        "& table { border-spacing: " + clm + "px " + row + "px; }",
      )
    } else {
      it
    }
  }

  show figure.caption: text.with(0.9em, fill: theme.muted)

  // Expose post metadata for tooling (`typst eval 'query(<post-meta>)'`).
  [#metadata(meta) <post-meta>]

  if is-html {
    let rendered = [
      #show: it => if zebraw { zebraw-init(it) } else { it }
      #body
    ]

    if standalone {
      // Minimal preview wrapper when invoking `typst watch` directly.
      html.elem(
        "html",
        attrs: ("lang": "en"),
        html.elem(
          "head",
          {
            html.elem("meta", attrs: ("charset": "UTF-8"))
            html.elem("meta", attrs: ("name": "viewport", "content": "width=device-width, initial-scale=1"))
            html.elem("title", title + " | " + site.title)
            html.elem("link", attrs: ("rel": "stylesheet", "href": "style-post.css"))
          },
        )
          + html.elem(
            "body",
            html.elem(
              "main",
              {
                html.elem("nav", attrs: ("class": "declare"), html.elem("a", [← #site.title], attrs: ("href": "../")))
                html.elem(
                  "article",
                  {
                    html.elem(
                      "header",
                      attrs: ("class": "post-header"),
                      {
                        html.elem("h1", title)
                        if date != none {
                          html.elem("div", attrs: ("class": "date"), date.display("[month repr:long] [day], [year]"))
                        }
                      },
                    )
                    rendered
                  },
                  attrs: ("class": "content"),
                )
              },
              attrs: ("class": "container"),
            ),
          ),
      )
    } else {
      // Default build mode: emit clean content only; scripts/compile.js wraps it in templates/post.html.
      rendered
    }
  } else {
    _make-pdf-title(title, date)
    body
  }
}
