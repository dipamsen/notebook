// Compatibility barrel re-exporting the modular library under `lib/`.
#import "lib/theme.typ": adapt, is-html, output-format, pick, site-config, theme
#import "lib/components.typ": (
  boxed,
  boxed-content,
  callout,
  canvas,
  custom-css,
  diagram,
  frame,
  hscroll,
  numbered,
  polyfill-html,
)
#import "lib/blog.typ": blog-post
