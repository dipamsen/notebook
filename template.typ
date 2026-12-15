// Compatibility barrel re-exporting the modular library under `lib/`.
#import "lib/theme.typ": adapt, is-html, output-format, pick, site-config, theme
#import "lib/components.typ": (
  boxed,
  boxed-content,
  callout,
  canvas,
  colored,
  custom-css,
  diagram,
  frame,
  hscroll,
  numbered,
  polyfill-html,
  shell,
  terminal,
)
#import "lib/blog.typ": blog-post
