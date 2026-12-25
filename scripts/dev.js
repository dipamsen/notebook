import fs from "fs";
import http from "http";
import os from "os";
import path from "path";
import { spawn } from "child_process";
import {
  BUILD_DIR,
  ROOT,
  compileAll,
  compilePostHtml,
  copyStaticAssets,
  generateListings,
  listSlugs,
  loadConfig,
  queryPostMeta,
  typstArgs,
} from "./compile.js";

const args = process.argv.slice(2);
const exposeHost = args.includes("--host");

// PDF live watch mode: `npm run watch:pdf -- <slug>`
if (args.includes("--pdf")) {
  const slug = args.find((a) => !a.startsWith("-"));
  if (!slug) {
    console.error("Usage: npm run watch:pdf -- <slug>");
    process.exit(1);
  }
  const pdfDir = path.join(BUILD_DIR, "page");
  fs.mkdirSync(pdfDir, { recursive: true });
  const pdfPath = path.join(pdfDir, `${slug}.pdf`);
  const child = spawn("typst", typstArgs("watch", slug, "pdf", pdfPath), { stdio: "inherit" });
  child.on("exit", (code) => process.exit(code ?? 0));
} else {
  startHtmlDevServer(args.find((a) => !a.startsWith("-")), exposeHost);
}

function getLanIps() {
  const ips = [];
  for (const nets of Object.values(os.networkInterfaces())) {
    for (const net of nets || []) {
      if (net.family === "IPv4" && !net.internal) {
        ips.push(net.address);
      }
    }
  }
  return ips;
}

function startHtmlDevServer(focusSlug, expose = false) {
  const port = Number(process.env.PORT) || 3000;
  const clients = new Set();

  const mimeTypes = {
    ".html": "text/html; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".js": "application/javascript; charset=utf-8",
    ".json": "application/json; charset=utf-8",
    ".xml": "application/rss+xml; charset=utf-8",
    ".svg": "image/svg+xml",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
    ".ttf": "font/ttf",
    ".woff2": "font/woff2",
    ".pdf": "application/pdf",
  };

  const reloadSnippet = `<script>
(() => {
  const es = new EventSource("/__reload");
  es.onmessage = (e) => { if (e.data === "reload") location.reload(); };
})();
</script>`;

  function broadcastReload() {
    for (const res of clients) {
      res.write("data: reload\n\n");
    }
  }

  // In-memory metadata of all posts for fast homepage/feed updates.
  const posts = new Map();

  function refreshListings(config = loadConfig()) {
    try {
      generateListings([...posts.values()], config);
    } catch (err) {
      console.error(`[error] homepage/feed: ${err.message}`);
    }
  }

  let compiling = false;
  let queued = new Set();

  async function rebuild(slugs) {
    for (const s of slugs) queued.add(s);
    if (compiling) return;
    compiling = true;

    while (queued.size > 0) {
      const batch = [...queued];
      queued = new Set();
      const config = loadConfig();
      const targets = batch.includes("*") ? (focusSlug ? [focusSlug] : listSlugs()) : batch;

      for (const slug of targets) {
        const srcPath = path.join(ROOT, "src", `${slug}.typ`);
        if (!fs.existsSync(srcPath)) {
          posts.delete(slug);
          for (const ext of [".html", ".pdf"]) {
            const out = path.join(BUILD_DIR, "page", `${slug}${ext}`);
            if (fs.existsSync(out)) fs.unlinkSync(out);
          }
          console.log(`[removed] src/${slug}.typ`);
          continue;
        }
        const start = performance.now();
        try {
          const post = await queryPostMeta(slug);
          posts.set(slug, post);
          if (post.html) {
            await compilePostHtml(post, config);
          } else {
            const htmlPath = path.join(BUILD_DIR, "page", `${slug}.html`);
            if (fs.existsSync(htmlPath)) fs.unlinkSync(htmlPath);
          }
          const ms = Math.round(performance.now() - start);
          console.log(`[rebuilt] src/${slug}.typ (${ms}ms)`);
        } catch (err) {
          console.error(`[error] src/${slug}.typ:\n${err.stderr || err.message}`);
        }
      }
      refreshListings(config);
      broadcastReload();
    }

    compiling = false;
  }

  // Debounced file watcher
  const timers = new Map();
  function debounce(key, fn, delay = 100) {
    clearTimeout(timers.get(key));
    timers.set(key, setTimeout(fn, delay));
  }

  function watchTarget(relPath, onChange) {
    const full = path.join(ROOT, relPath);
    if (!fs.existsSync(full)) return;
    fs.watch(full, { persistent: true }, (_event, filename) => {
      onChange(filename ? filename.toString() : path.basename(relPath));
    });
  }

  // Watch Typst posts
  watchTarget("src", (filename) => {
    if (!filename.endsWith(".typ")) return;
    const slug = filename.slice(0, -4);
    if (focusSlug && slug !== focusSlug) return;
    debounce(`post:${slug}`, () => rebuild([slug]));
  });

  // Watch shared Typst libs & the post template (affect every post)
  for (const shared of ["lib", "template.typ", "site.json"]) {
    watchTarget(shared, () => {
      debounce("shared", () => rebuild(["*"]));
    });
  }
  watchTarget("templates", (filename) => {
    if (filename === "index.html") {
      debounce("index", () => {
        console.log("[regenerated] build/index.html");
        refreshListings();
        broadcastReload();
      });
    } else if (filename === "post.html") {
      debounce("shared", () => rebuild(["*"]));
    }
  });

  // Watch static stylesheets & assets, syncing into build/ before reloading
  for (const dir of ["styles", "assets"]) {
    watchTarget(dir, (filename) => {
      debounce(`static:${dir}`, () => {
        try {
          copyStaticAssets();
          console.log(`[synced] ${dir}/${filename}`);
          broadcastReload();
        } catch (err) {
          console.error(`[error] static sync: ${err.message}`);
        }
      });
    });
  }

  // Local HTTP server (serves strictly from build/) with SSE live-reload
  const server = http.createServer((req, res) => {
    const urlPath = decodeURIComponent((req.url || "/").split("?")[0]);

    if (urlPath === "/__reload") {
      res.writeHead(200, {
        "Content-Type": "text/event-stream",
        "Cache-Control": "no-cache",
        Connection: "keep-alive",
      });
      res.write(": connected\n\n");
      clients.add(res);
      req.on("close", () => clients.delete(res));
      return;
    }

    const rel = urlPath === "/" ? "index.html" : urlPath.replace(/^\/+/, "");
    let filePath = path.resolve(BUILD_DIR, rel);
    const isInsideBuild = (p) => p === BUILD_DIR || p.startsWith(BUILD_DIR + path.sep);

    if (isInsideBuild(filePath) && (!fs.existsSync(filePath) || !fs.statSync(filePath).isFile())) {
      const htmlFallback = `${filePath}.html`;
      if (fs.existsSync(htmlFallback) && fs.statSync(htmlFallback).isFile()) {
        filePath = htmlFallback;
      }
    }

    if (!isInsideBuild(filePath) || !fs.existsSync(filePath) || !fs.statSync(filePath).isFile()) {
      res.writeHead(404, { "Content-Type": "text/plain" });
      res.end("Not found");
      return;
    }

    const ext = path.extname(filePath).toLowerCase();
    res.writeHead(200, {
      "Content-Type": mimeTypes[ext] || "application/octet-stream",
      "Cache-Control": "no-store",
    });

    if (ext === ".html") {
      const html = fs.readFileSync(filePath, "utf8");
      const injected = html.includes("</body>")
        ? html.replace("</body>", `${reloadSnippet}\n</body>`)
        : html + reloadSnippet;
      res.end(injected);
    } else {
      fs.createReadStream(filePath).pipe(res);
    }
  });

  const bindHost = expose ? "0.0.0.0" : "127.0.0.1";
  server.listen(port, bindHost, async () => {
    const suffix = focusSlug ? `/page/${focusSlug}` : "/";
    console.log(`Dev server running at http://localhost:${port}${suffix}`);
    if (expose) {
      for (const ip of getLanIps()) {
        console.log(`  Network: http://${ip}:${port}${suffix}`);
      }
    }
    compiling = true;
    try {
      const all = await compileAll({
        slugs: focusSlug ? [focusSlug] : [],
        pdf: false,
      });
      for (const p of all) posts.set(p.path, p);
    } catch (err) {
      console.error(`[error] ${err.message}`);
    }
    compiling = false;
    if (queued.size > 0) rebuild([]);
    console.log(
      focusSlug
        ? `Watching src/${focusSlug}.typ...`
        : "Watching src/, lib/, templates/, styles/, and assets/ for changes...",
    );
  });
}
