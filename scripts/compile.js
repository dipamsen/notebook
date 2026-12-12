import fs from "fs";
import os from "os";
import path from "path";
import { execFile } from "child_process";
import { promisify } from "util";
import { pathToFileURL } from "url";

const execFileAsync = promisify(execFile);

export const ROOT = process.cwd();

const pdfNavIcon = `<svg viewBox="0 0 24 24" class="icon" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
  <path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/>
  <polyline points="14 2 14 8 20 8"/>
  <line x1="16" y1="13" x2="8" y2="13"/>
  <line x1="16" y1="17" x2="8" y2="17"/>
</svg>`;

const dateFmt = new Intl.DateTimeFormat("en-US", {
  day: "numeric",
  month: "long",
  year: "numeric",
});

export function loadConfig() {
  const pages = JSON.parse(fs.readFileSync(path.join(ROOT, "pages.json"), "utf8"));
  const site = JSON.parse(fs.readFileSync(path.join(ROOT, "site.json"), "utf8"));
  const postTemplate = fs.readFileSync(path.join(ROOT, "templates/post.html"), "utf8");
  return { pages, site, postTemplate };
}

function escapeHtml(str = "") {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function getSharedDepsMtime() {
  const paths = [
    "site.json",
    "pages.json",
    "template.typ",
    "templates/post.html",
    "scripts/compile.js",
  ];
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

function escapeXml(str = "") {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");
}

function getBaseUrl(site) {
  return (site.url || "").replace(/\/+$/, "");
}

function getPostUrl(page, site) {
  const base = getBaseUrl(site);
  const isPdfOnly = page.pdf && page.html === false;
  const suffix = isPdfOnly ? `page/${encodeURIComponent(page.path)}.pdf` : `page/${encodeURIComponent(page.path)}`;
  return base ? `${base}/${suffix}` : suffix;
}

export function generateRssFeed(config = loadConfig()) {
  const { pages, site } = config;
  const baseUrl = getBaseUrl(site);
  const feedUrl = `${baseUrl}/feed.xml`;
  const visible = pages
    .filter((p) => !p.hidden)
    .slice()
    .sort((a, b) => b.date.localeCompare(a.date));

  const items = visible
    .map((page) => {
      const link = getPostUrl(page, site);
      const pubDate = new Date(page.date + "T00:00:00Z").toUTCString();
      return `    <item>
      <title>${escapeXml(page.title)}</title>
      <link>${escapeXml(link)}</link>
      <guid isPermaLink="true">${escapeXml(link)}</guid>
      <pubDate>${pubDate}</pubDate>
      <description>${escapeXml(page.description || "")}</description>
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

  fs.writeFileSync(path.join(ROOT, "feed.xml"), rss, "utf8");
  console.log("Generated feed.xml");
}

function wrapHtml(rawTypstHtml, page, site, postTemplate) {
  const headMatch = rawTypstHtml.match(/<head>([\s\S]*?)<\/head>/i);
  const bodyMatch = rawTypstHtml.match(/<body>([\s\S]*?)<\/body>/i);

  const headContent = headMatch ? headMatch[1] : "";
  const bodyContent = wrapBlockMath(bodyMatch ? bodyMatch[1] : rawTypstHtml);

  const styles = (headContent.match(/<style[\s\S]*?<\/style>/gi) || []).join("\n    ");
  const formattedDate = dateFmt.format(new Date(page.date + "T00:00:00"));
  const canonicalUrl = getPostUrl(page, site);
  const pdfLink = page.pdf
    ? `<a href="${encodeURIComponent(page.path)}.pdf" class="nav-pdf" title="Download PDF" aria-label="Open PDF version of ${escapeHtml(page.title)}">${pdfNavIcon}<span>pdf</span></a>`
    : "";

  const baseUrl = getBaseUrl(site);
  const imageUrl = page.image
    ? /^https?:\/\//i.test(page.image)
      ? page.image
      : `${baseUrl}/${page.image.replace(/^\/+/, "")}`
    : "";
  const twitterCard = imageUrl ? "summary_large_image" : "summary";
  const socialImageTags = imageUrl
    ? `\n    <meta property="og:image" content="${escapeHtml(imageUrl)}" />\n    <meta name="twitter:image" content="${escapeHtml(imageUrl)}" />`
    : "";

  const replacements = {
    "{{title}}": escapeHtml(page.title),
    "{{description}}": escapeHtml(page.description || ""),
    "{{canonicalUrl}}": escapeHtml(canonicalUrl),
    "{{twitterCard}}": twitterCard,
    "{{socialImageTags}}": socialImageTags,
    "{{siteTitle}}": escapeHtml(site.title),
    "{{siteSubtitle}}": escapeHtml(site.subtitle),
    "{{github}}": escapeHtml(site.github),
    "{{isoDate}}": escapeHtml(page.date),
    "{{formattedDate}}": escapeHtml(formattedDate),
    "{{pdfLink}}": pdfLink,
    "{{styles}}": styles,
    "{{content}}": bodyContent,
  };

  let out = postTemplate;
  for (const [token, value] of Object.entries(replacements)) {
    out = out.replaceAll(token, () => value);
  }
  return out;
}

export async function compilePostHtml(page, config = loadConfig()) {
  const { site, postTemplate } = config;
  const srcPath = path.join(ROOT, "src", `${page.path}.typ`);
  const htmlPath = path.join(ROOT, "page", `${page.path}.html`);
  const tmpHtml = path.join(
    os.tmpdir(),
    `notebook-${page.path}-${process.pid}-${Date.now()}-${Math.random().toString(36).slice(2)}.html`,
  );

  try {
    await execFileAsync("typst", [
      "compile",
      srcPath,
      "--root",
      ROOT,
      "--format",
      "html",
      "--features",
      "html",
      "--font-path",
      path.join(ROOT, "assets/fonts"),
      "--input",
      "fmt=html",
      tmpHtml,
    ]);
    const rawHtml = fs.readFileSync(tmpHtml, "utf8");
    fs.writeFileSync(htmlPath, wrapHtml(rawHtml, page, site, postTemplate), "utf8");
  } finally {
    if (fs.existsSync(tmpHtml)) fs.unlinkSync(tmpHtml);
  }
}

export async function compilePostPdf(page) {
  const srcPath = path.join(ROOT, "src", `${page.path}.typ`);
  const pdfPath = path.join(ROOT, "page", `${page.path}.pdf`);
  await execFileAsync("typst", [
    "compile",
    srcPath,
    "--root",
    ROOT,
    "--format",
    "pdf",
    "--features",
    "html",
    "--font-path",
    path.join(ROOT, "assets/fonts"),
    "--input",
    "fmt=pdf",
    pdfPath,
  ]);
}

export async function compileAll({ force = false, slugs = [] } = {}) {
  const config = loadConfig();
  const sharedMtime = getSharedDepsMtime();
  const targetPages =
    slugs.length > 0 ? config.pages.filter((p) => slugs.includes(p.path)) : config.pages;

  if (targetPages.length === 0) {
    throw new Error(`No matching pages for: ${slugs.join(", ")}`);
  }

  await Promise.all(
    targetPages.map(async (page) => {
      const srcPath = path.join(ROOT, "src", `${page.path}.typ`);
      const htmlPath = path.join(ROOT, "page", `${page.path}.html`);
      const pdfPath = path.join(ROOT, "page", `${page.path}.pdf`);
      const tasks = [];

      if (needsRebuild(srcPath, htmlPath, sharedMtime, force)) {
        tasks.push(
          compilePostHtml(page, config).then(() =>
            console.log(`Compiled src/${page.path}.typ -> page/${page.path}.html`),
          ),
        );
      } else {
        console.log(`Up to date: page/${page.path}.html`);
      }

      if (page.pdf) {
        if (needsRebuild(srcPath, pdfPath, sharedMtime, force)) {
          tasks.push(
            compilePostPdf(page).then(() =>
              console.log(`Compiled src/${page.path}.typ -> page/${page.path}.pdf`),
            ),
          );
        } else {
          console.log(`Up to date: page/${page.path}.pdf`);
        }
      }

      await Promise.all(tasks);
    }),
  );

  generateRssFeed(config);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  const force = args.includes("--force") || args.includes("-f");
  const slugs = args.filter((a) => !a.startsWith("-"));
  await compileAll({ force, slugs });
}
