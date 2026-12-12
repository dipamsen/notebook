# Notebook

Typst-powered blogging site. Uses Typst HTML export to generate static HTML pages as well as PDFs for posts.

## Structure

- `src/<slug>.typ` — Typst source files
- `site.json` — site-specific metadata and theme colors
- `pages.json` — post index and per-post options
- `templates/post.html` — HTML template wrapping compiled Typst content
- `lib/` — reusable dual-target Typst library
- `page/` — compiled HTML/PDF outputs

## Commands

- `npm run new -- <slug>` — scaffold a new post in `src/` and add it to `pages.json` (interactive if run without arguments; supports `--title`, `--desc`, `--pdf`, `--draft`)
- `npm run dev` — local dev server (`http://localhost:3000`) with live rebuild & browser auto-reload
- `npm run compile` — incremental parallel build (`-- --force` for full rebuild, or `-- <slug>` for one post)
- `npm run watch:pdf -- <slug>` — live PDF watch via `typst watch`

## License

MIT License
