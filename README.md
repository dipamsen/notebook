# Notebook

Typst-powered blogging site. Uses Typst HTML export to generate static HTML pages as well as PDFs for posts.

## Structure

- `src/<slug>.typ` — posts. Each post's metadata lives in its `#show: blog-post.with(...)` call (see below)
- `site.json` — site-specific metadata and theme colors
- `templates/post.html` — HTML template wrapping compiled Typst content
- `templates/index.html` — homepage template (the post list is rendered at build time)
- `lib/` — reusable dual-target Typst library
- `styles/` — stylesheets (`style.css`, `style-post.css`)
- `assets/` — static assets and fonts

Everything generated lands in `build/` (gitignored).

## Post metadata

```typst
#show: blog-post.with(
  title: "My Post",                              // required
  date: datetime(day: 25, month: 12, year: 2026), // required
  description: "Shown on the homepage, feed and social cards.",
  pdf: true,       // also export page/<slug>.pdf
  pdf-only: true,  // PDF-only post (skips HTML output)
  hidden: true,    // draft: built, but not listed on the homepage or feed
  image: "assets/cover.png", // social preview image
)
```

## Commands

- `npm run new -- <slug>` — scaffold a new post in `src/` (interactive if run without arguments; supports `--title`, `--desc`, `--pdf`, `--draft`)
- `npm run dev` — local dev server (`http://localhost:3000`) with live rebuild & browser auto-reload (`-- <slug>` to focus on one post)
- `npm run compile` — incremental parallel build (`-- --force` for full rebuild, or `-- <slug>` for one post)
- `npm run watch:pdf -- <slug>` — live PDF watch via `typst watch`

Requires the Typst version pinned in `package.json` (`"typst"`); the build warns on a mismatch.

## Deployment

`.github/workflows/deploy.yml` builds the site on every push and PR. Pushes to `main` are deployed to GitHub Pages (repository settings → Pages → Source: **GitHub Actions**).

## License

MIT License
