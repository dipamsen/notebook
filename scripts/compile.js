import fs from "fs";
import os from "os";
import path from "path";
import { execFile } from "child_process";
import { promisify } from "util";
import { pathToFileURL } from "url";

const execFileAsync = promisify(execFile);

export const ROOT = process.cwd();
export const BUILD_DIR = path.join(ROOT, "build");
const SRC_DIR = path.join(ROOT, "src");
const OUT_DIR = path.join(BUILD_DIR, "page");

const pdfIcon = `<svg viewBox="0 0 24 24" class="icon" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
  <path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/>
  <polyline points="14 2 14 8 20 8"/>
  <line x1="16" y1="13" x2="8" y2="13"/>
  <line x1="16" y1="17" x2="8" y2="17"/>
</svg>`;

const longDateFmt = new Intl.DateTimeFormat("en-US", {
  day: "numeric",
  month: "long",
  year: "numeric",
  timeZone: "UTC",
});

const shortDateFmt = new Intl.DateTimeFormat("en-US", {
  day: "numeric",
  month: "short",
  year: "numeric",
  timeZone: "UTC",
});

const formatDate = (fmt, isoDate) => fmt.format(new Date(isoDate + "T00:00:00Z"));

// ---------------------------------------------------------------------------
// Config, discovery & Typst version check
// ---------------------------------------------------------------------------

export function loadConfig() {
  const read = (rel) => fs.readFileSync(path.join(ROOT, rel), "utf8");
  return {
    site: JSON.parse(read("site.json")),
    postTemplate: read("templates/post.html"),
    indexTemplate: read("templates/index.html"),
  };
}

/** Every top-level `src/<slug>.typ` is a post. */
export function listSlugs() {
  return fs
    .readdirSync(SRC_DIR, { withFileTypes: true })
    .filter((e) => e.isFile() && e.name.endsWith(".typ"))
    .map((e) => e.name.slice(0, -4))
    .sort();
}

function getSharedDepsMtime() {
  const paths = ["site.json", "template.typ", "templates/post.html", "scripts/compile.js"];
  const libDir = path.join(ROOT, "lib");
  if (fs.existsSync(libDir)) {
    for (const file of fs.readdirSync(libDir)) {
      paths.push(path.join("lib", file));
    }
  }
  let maxMtime = 0;
  for (const rel of paths) {
    const full = path.join(ROOT, rel);
    if (fs.existsSync(full)) {
      maxMtime = Math.max(maxMtime, fs.statSync(full).mtimeMs);
    }
  }
  return maxMtime;
}

function needsRebuild(srcPath, outPath, sharedMtime, force) {
  if (force || !fs.existsSync(outPath)) return true;
  const outMtime = fs.statSync(outPath).mtimeMs;
  const srcMtime = fs.statSync(srcPath).mtimeMs;
  return Math.max(srcMtime, sharedMtime) > outMtime;
}

/** Warn when the local Typst differs from the version pinned in package.json (`"typst"`). */
async function checkTypstVersion() {
  let pinned;
  try {
    pinned = JSON.parse(fs.readFileSync(path.join(ROOT, "package.json"), "utf8")).typst;
  } catch {}
  if (!pinned) return;
  try {
    const { stdout } = await execFileAsync("typst", ["--version"]);
    const installed = (stdout.match(/\d+\.\d+\.\d+/) || [""])[0];
    const majorMinor = (v) => v.split(".").slice(0, 2).join(".");
    if (majorMinor(installed) !== majorMinor(pinned)) {
      console.warn(
        `warning: Typst ${installed || "(unknown)"} is installed, but this site is built with Typst ${pinned}. ` +
          `HTML export is experimental and output may differ.`,
      );
    }
  } catch {
    throw new Error("Could not run `typst`. Install Typst " + pinned + " and make sure it is on PATH.");
  }
}

// ---------------------------------------------------------------------------
// HTML helpers
// ---------------------------------------------------------------------------

function escapeHtml(str = "") {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function escapeXml(str = "") {
  return escapeHtml(str).replace(/'/g, "&apos;");
}

function fillTemplate(template, replacements) {
  let out = template;
  for (const [token, value] of Object.entries(replacements)) {
    out = out.replaceAll(`{{${token}}}`, () => value);
  }
  return out;
}

function wrapBlockMath(html) {
  let out = "";
  let i = 0;
  let depth = 0;
  let inTopBlock = false;
  const tagRe = /<(\/)?math\b([^>]*)>/gi;

  for (const m of html.matchAll(tagRe)) {
    const isClose = Boolean(m[1]);
    const attrs = m[2] || "";
    const start = m.index;
    const end = start + m[0].length;

    if (!isClose) {
      if (depth === 0 && /\bdisplay\s*=\s*"block"/i.test(attrs)) {
        out += html.slice(i, start) + '<div class="math-block">' + m[0];
        i = end;
        inTopBlock = true;
      }
      depth++;
    } else {
      depth = Math.max(0, depth - 1);
      if (depth === 0 && inTopBlock) {
        out += html.slice(i, end) + "</div>";
        i = end;
        inTopBlock = false;
      }
    }
  }
  out += html.slice(i);
  return out;
}

function getBaseUrl(site) {
  return (site.url || "").replace(/\/+$/, "");
}

function isPdfOnly(post) {
  return post.pdf && !post.html;
}

function postHref(post) {
  const slug = encodeURIComponent(post.path);
  return isPdfOnly(post) ? `page/${slug}.pdf` : `page/${slug}`;
}

function getPostUrl(post, site) {
  const base = getBaseUrl(site);
  return base ? `${base}/${postHref(post)}` : postHref(post);
}

/** Visible (non-draft) posts, newest first. */
function listedPosts(posts) {
  return posts
    .filter((p) => !p.hidden)
    .sort((a, b) => b.date.localeCompare(a.date) || a.title.localeCompare(b.title));
}

// ---------------------------------------------------------------------------
// Post metadata via `typst eval`
// ---------------------------------------------------------------------------

/** Reads `<post-meta>` from `src/<slug>.typ` using `typst eval`. */
export async function queryPostMeta(slug) {
  const srcPath = path.join(SRC_DIR, `${slug}.typ`);
  const { stdout } = await execFileAsync("typst", [
    "eval",
    "query(<post-meta>).map(m => m.value)",
    "--in",
    srcPath,
    "--root",
    ROOT,
    "--font-path",
    path.join(ROOT, "assets/fonts"),
    "--input",
    "meta-only=true",
  ]);
  const list = JSON.parse(stdout);
  if (list.length === 0) {
    throw new Error(
      `src/${slug}.typ: no <post-meta> found. Does the file use \`#show: blog-post.with(...)\`?`,
    );
  }
  const raw = list[0];
  const post = {
    path: slug,
    title: raw.title,
    date: raw.date,
    description: raw.description || "",
    pdf: Boolean(raw.pdf),
    html: raw.html !== false,
    hidden: Boolean(raw.hidden),
  };
  if (raw.image) post.image = raw.image;

  if (typeof post.title !== "string" || post.title.trim() === "") {
    throw new Error(`src/${slug}.typ: \`title\` is required in blog-post.with(...)`);
  }
  if (typeof post.date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(post.date)) {
    throw new Error(
      `src/${slug}.typ: \`date\` is required in blog-post.with(...), e.g. \`date: datetime(day: 1, month: 1, year: 2026)\``,
    );
  }
  return post;
}

// ---------------------------------------------------------------------------
// Post compilation
// ---------------------------------------------------------------------------

function wrapPostHtml(rawTypstHtml, post, site, postTemplate) {
  const headMatch = rawTypstHtml.match(/<head>([\s\S]*?)<\/head>/i);
  const bodyMatch = rawTypstHtml.match(/<body>([\s\S]*?)<\/body>/i);

  const headContent = headMatch ? headMatch[1] : "";
  const bodyContent = wrapBlockMath(bodyMatch ? bodyMatch[1] : rawTypstHtml);

  const styles = (headContent.match(/<style[\s\S]*?<\/style>/gi) || []).join("\n    ");
  const pdfLink = post.pdf
    ? `<a href="${encodeURIComponent(post.path)}.pdf" class="nav-pdf" title="Download PDF" aria-label="Open PDF version of ${escapeHtml(post.title)}">${pdfIcon}<span>pdf</span></a>`
    : "";

  const baseUrl = getBaseUrl(site);
  const imageUrl = post.image
    ? /^https?:\/\//i.test(post.image)
      ? post.image
      : `${baseUrl}/${post.image.replace(/^\/+/, "")}`
    : "";
  const socialImageTags = imageUrl
    ? `\n    <meta property="og:image" content="${escapeHtml(imageUrl)}" />\n    <meta name="twitter:image" content="${escapeHtml(imageUrl)}" />`
    : "";

  return fillTemplate(postTemplate, {
    title: escapeHtml(post.title),
    description: escapeHtml(post.description),
    canonicalUrl: escapeHtml(getPostUrl(post, site)),
    twitterCard: imageUrl ? "summary_large_image" : "summary",
    socialImageTags,
    siteTitle: escapeHtml(site.title),
    siteSubtitle: escapeHtml(site.subtitle),
    github: escapeHtml(site.github),
    isoDate: escapeHtml(post.date),
    formattedDate: escapeHtml(formatDate(longDateFmt, post.date)),
    pdfLink,
    styles,
    content: bodyContent,
  });
}

export function typstArgs(subcommand, slug, fmt, outPath) {
  return [
    subcommand,
    path.join(SRC_DIR, `${slug}.typ`),
    "--root",
    ROOT,
    "--format",
    fmt,
    "--features",
    "html",
    "--font-path",
    path.join(ROOT, "assets/fonts"),
    "--input",
    `fmt=${fmt}`,
    outPath,
  ];
}

function removeIfExists(file) {
  if (fs.existsSync(file)) {
    fs.unlinkSync(file);
    console.log(`Removed ${path.relative(ROOT, file)}`);
  }
}

export async function compilePostHtml(post, config = loadConfig()) {
  const { site, postTemplate } = config;
  const htmlPath = path.join(OUT_DIR, `${post.path}.html`);
  const tmpHtml = path.join(
    os.tmpdir(),
    `notebook-${post.path}-${process.pid}-${Date.now()}-${Math.random().toString(36).slice(2)}.html`,
  );

  try {
    await execFileAsync("typst", typstArgs("compile", post.path, "html", tmpHtml), {
      maxBuffer: 64 * 1024 * 1024,
    });
    const rawHtml = fs.readFileSync(tmpHtml, "utf8");
    fs.mkdirSync(OUT_DIR, { recursive: true });
    fs.writeFileSync(htmlPath, wrapPostHtml(rawHtml, post, site, postTemplate), "utf8");
  } finally {
    if (fs.existsSync(tmpHtml)) fs.unlinkSync(tmpHtml);
  }
}

export async function compilePostPdf(slug) {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  await execFileAsync("typst", typstArgs("compile", slug, "pdf", path.join(OUT_DIR, `${slug}.pdf`)), {
    maxBuffer: 64 * 1024 * 1024,
  });
}

// ---------------------------------------------------------------------------
// Static assets, homepage & feed
// ---------------------------------------------------------------------------

/** Copies static stylesheets and assets into `build/`. */
export function copyStaticAssets({ clean = false } = {}) {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  fs.copyFileSync(path.join(ROOT, "styles/style.css"), path.join(BUILD_DIR, "style.css"));
  fs.copyFileSync(path.join(ROOT, "styles/style-post.css"), path.join(OUT_DIR, "style-post.css"));

  const assetsSrc = path.join(ROOT, "assets");
  const assetsDst = path.join(BUILD_DIR, "assets");
  if (clean && fs.existsSync(assetsDst)) {
    fs.rmSync(assetsDst, { recursive: true, force: true });
  }
  if (fs.existsSync(assetsSrc)) {
    fs.cpSync(assetsSrc, assetsDst, { recursive: true, force: true });
  }
}

function renderPostListItem(post) {
  const title = escapeHtml(post.title);
  const href = escapeHtml(postHref(post));
  const pdfOnly = isPdfOnly(post);
  const pdfLabel = `${pdfIcon}<span>pdf</span>`;

  let badge = "";
  if (pdfOnly) {
    badge = `<span class="pdf pdf-static" aria-hidden="true">${pdfLabel}</span>`;
  } else if (post.pdf) {
    badge = `<a href="page/${escapeHtml(encodeURIComponent(post.path))}.pdf" class="pdf" title="PDF version of ${title}" aria-label="Open PDF version of ${title}">${pdfLabel}</a>`;
  }
  const ariaLabel = pdfOnly ? ` aria-label="${title} (PDF)"` : "";

  return `        <article class="post">
          <div class="post-top">
            <h2><a class="post-link" href="${href}"${ariaLabel}>${title}</a>${badge}</h2>
            <time class="date" datetime="${escapeHtml(post.date)}">${escapeHtml(formatDate(shortDateFmt, post.date))}</time>
          </div>
          <p class="description">${escapeHtml(post.description)}</p>
        </article>`;
}

export function generateIndex(posts, config = loadConfig()) {
  const { site, indexTemplate } = config;
  const html = fillTemplate(indexTemplate, {
    siteTitle: escapeHtml(site.title),
    siteSubtitle: escapeHtml(site.subtitle),
    siteUrl: escapeHtml(getBaseUrl(site) + "/"),
    github: escapeHtml(site.github),
    posts: listedPosts(posts).map(renderPostListItem).join("\n"),
  });
  fs.mkdirSync(BUILD_DIR, { recursive: true });
  fs.writeFileSync(path.join(BUILD_DIR, "index.html"), html, "utf8");
  console.log("Generated build/index.html");
}

export function generateRssFeed(posts, config = loadConfig()) {
  const { site } = config;
  const baseUrl = getBaseUrl(site);
  const feedUrl = `${baseUrl}/feed.xml`;

  const items = listedPosts(posts)
    .map((post) => {
      const link = getPostUrl(post, site);
      const pubDate = new Date(post.date + "T00:00:00Z").toUTCString();
      return `    <item>
      <title>${escapeXml(post.title)}</title>
      <link>${escapeXml(link)}</link>
      <guid isPermaLink="true">${escapeXml(link)}</guid>
      <pubDate>${pubDate}</pubDate>
      <description>${escapeXml(post.description)}</description>
    </item>`;
    })
    .join("\n");

  const rss = `<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">
  <channel>
    <title>${escapeXml(site.title)}</title>
    <link>${escapeXml(baseUrl)}/</link>
    <description>${escapeXml(site.subtitle)}</description>
    <language>en</language>
    <atom:link href="${escapeXml(feedUrl)}" rel="self" type="application/rss+xml" />
${items}
  </channel>
</rss>
`;

  fs.mkdirSync(BUILD_DIR, { recursive: true });
  fs.writeFileSync(path.join(BUILD_DIR, "feed.xml"), rss, "utf8");
  console.log("Generated build/feed.xml");
}

export function generateListings(posts, config = loadConfig()) {
  generateIndex(posts, config);
  generateRssFeed(posts, config);
}

// ---------------------------------------------------------------------------
// Full / incremental build
// ---------------------------------------------------------------------------

function pruneRemovedPosts(allSlugs) {
  if (!fs.existsSync(OUT_DIR)) return;
  const slugSet = new Set(allSlugs);
  for (const file of fs.readdirSync(OUT_DIR)) {
    if (!file.endsWith(".html") && !file.endsWith(".pdf")) continue;
    const slug = file.replace(/\.(html|pdf)$/, "");
    if (!slugSet.has(slug)) removeIfExists(path.join(OUT_DIR, file));
  }
}

export async function compileAll({ force = false, slugs = [], pdf = true } = {}) {
  await checkTypstVersion();
  const config = loadConfig();
  const sharedMtime = getSharedDepsMtime();
  const allSlugs = listSlugs();

  const unknown = slugs.filter((s) => !allSlugs.includes(s));
  if (unknown.length > 0) {
    throw new Error(`No such post(s) in src/: ${unknown.join(", ")}`);
  }

  copyStaticAssets({ clean: force });
  pruneRemovedPosts(allSlugs);

  const failures = [];
  const allPosts = (
    await Promise.all(
      allSlugs.map(async (slug) => {
        try {
          return await queryPostMeta(slug);
        } catch (err) {
          failures.push({ slug, err });
          return null;
        }
      }),
    )
  ).filter(Boolean);

  const targets =
    slugs.length > 0 ? allPosts.filter((p) => slugs.includes(p.path)) : allPosts;

  await Promise.all(
    targets.map(async (post) => {
      const srcPath = path.join(SRC_DIR, `${post.path}.typ`);
      const htmlPath = path.join(OUT_DIR, `${post.path}.html`);
      const pdfPath = path.join(OUT_DIR, `${post.path}.pdf`);
      const tasks = [];

      if (post.html) {
        if (needsRebuild(srcPath, htmlPath, sharedMtime, force)) {
          tasks.push(
            compilePostHtml(post, config).then(() =>
              console.log(`Compiled src/${post.path}.typ -> build/page/${post.path}.html`),
            ),
          );
        } else {
          console.log(`Up to date: build/page/${post.path}.html`);
        }
      } else {
        removeIfExists(htmlPath);
      }

      if (pdf) {
        if (post.pdf) {
          if (needsRebuild(srcPath, pdfPath, sharedMtime, force)) {
            tasks.push(
              compilePostPdf(post.path).then(() =>
                console.log(`Compiled src/${post.path}.typ -> build/page/${post.path}.pdf`),
              ),
            );
          } else {
            console.log(`Up to date: build/page/${post.path}.pdf`);
          }
        } else {
          removeIfExists(pdfPath);
        }
      }

      try {
        await Promise.all(tasks);
      } catch (err) {
        failures.push({ slug: post.path, err });
      }
    }),
  );

  generateListings(allPosts, config);

  if (failures.length > 0) {
    for (const { slug, err } of failures) {
      console.error(`\n[error] src/${slug}.typ:\n${err.stderr || err.message}`);
    }
    throw new Error(`${failures.length} post(s) failed to build`);
  }
  return allPosts;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  const force = args.includes("--force") || args.includes("-f");
  const slugs = args.filter((a) => !a.startsWith("-"));
  try {
    await compileAll({ force, slugs });
  } catch (err) {
    console.error(err.message);
    process.exit(1);
  }
}
