import fs from "fs";
import http from "http";
import os from "os";
import path from "path";
import { spawn } from "child_process";
import { ROOT, compilePostHtml, loadConfig } from "./compile.js";

const args = process.argv.slice(2);
const exposeHost = args.includes("--host");

// PDF live watch mode: `npm run watch:pdf -- <slug>`
if (args.includes("--pdf")) {
  const slug = args.find((a) => !a.startsWith("-"));
  if (!slug) {
    console.error("Usage: npm run watch:pdf -- <slug>");
    process.exit(1);
  }
  const srcPath = path.join(ROOT, "src", `${slug}.typ`);
  const pdfPath = path.join(ROOT, "page", `${slug}.pdf`);
  const child = spawn(
    "typst",
    [
      "watch",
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
    ],
    { stdio: "inherit" },
  );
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

  function resolvePage(slug, pages) {
    const found = pages.find((p) => p.path === slug);
    if (found) return found;
    return {
      title: slug,
      description: "",
      path: slug,
      date: new Date().toISOString().slice(0, 10),
      pdf: false,
    };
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
      const targets = batch.includes("*")
        ? focusSlug
          ? [resolvePage(focusSlug, config.pages)]
          : config.pages
        : batch.map((s) => resolvePage(s, config.pages));

      for (const page of targets) {
        const srcPath = path.join(ROOT, "src", `${page.path}.typ`);
        if (!fs.existsSync(srcPath)) continue;
        const start = performance.now();
        try {
          await compilePostHtml(page, config);
          const ms = Math.round(performance.now() - start);
          console.log(`[rebuilt] page/${page.path}.html (${ms}ms)`);
        } catch (err) {
          console.error(`[error] src/${page.path}.typ:\n${err.stderr || err.message}`);
        }
      }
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

  // Watch shared Typst libs & HTML templates
  for (const shared of ["lib", "templates", "template.typ", "site.json", "pages.json"]) {
    watchTarget(shared, () => {
      debounce("shared", () => rebuild(["*"]));
    });
  }

  // Watch static assets that only need a browser reload
  for (const asset of ["index.html", "style.css", "page/style-post.css"]) {
    watchTarget(asset, (filename) => {
      debounce(`asset:${asset}`, () => {
        console.log(`[reload] ${filename}`);
        broadcastReload();
      });
    });
  }

  // Local HTTP server with SSE live-reload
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
    let filePath = path.resolve(ROOT, rel);

    if (filePath.startsWith(ROOT) && (!fs.existsSync(filePath) || !fs.statSync(filePath).isFile())) {
      const htmlFallback = `${filePath}.html`;
      if (fs.existsSync(htmlFallback) && fs.statSync(htmlFallback).isFile()) {
        filePath = htmlFallback;
      }
    }

    if (!filePath.startsWith(ROOT) || !fs.existsSync(filePath) || !fs.statSync(filePath).isFile()) {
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
    if (focusSlug) {
      console.log(`Watching src/${focusSlug}.typ...`);
      await rebuild([focusSlug]);
    } else {
      console.log("Watching src/, lib/, templates/, and stylesheets for changes...");
    }
  });
}
