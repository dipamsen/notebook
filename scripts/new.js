import fs from "fs";
import path from "path";
import readline from "readline/promises";
import { stdin as input, stdout as output } from "process";

const ROOT = process.cwd();

function parseArgs(argv) {
  const opts = {
    slug: "",
    title: "",
    description: "",
    pdf: false,
    hidden: false,
    noIndex: false,
  };

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--title" || arg === "-t") {
      opts.title = argv[++i] || "";
    } else if (arg === "--desc" || arg === "--description" || arg === "-d") {
      opts.description = argv[++i] || "";
    } else if (arg === "--pdf") {
      opts.pdf = true;
    } else if (arg === "--draft" || arg === "--hidden") {
      opts.hidden = true;
    } else if (arg === "--no-index") {
      opts.noIndex = true;
    } else if (arg === "--help" || arg === "-h") {
      console.log(`Usage: npm run new -- <slug> [options]

Options:
  -t, --title <text>   Post title (defaults to title-cased slug)
  -d, --desc <text>    Short description for homepage and meta tags
      --pdf            Enable PDF export in pages.json
      --draft          Add "hidden": true in pages.json
      --no-index       Create src/<slug>.typ without modifying pages.json

Run without arguments for interactive prompts.`);
      process.exit(0);
    } else if (!arg.startsWith("-") && !opts.slug) {
      opts.slug = arg;
    }
  }

  return opts;
}

function slugToTitle(slug) {
  return slug
    .split("-")
    .filter(Boolean)
    .map((w) => w[0].toUpperCase() + w.slice(1))
    .join(" ");
}

function escapeTypstString(str) {
  return str.replace(/\\/g, "\\\\").replace(/"/g, '\\"');
}

async function promptMissing(opts) {
  const rl = readline.createInterface({ input, output });
  try {
    if (!opts.slug) {
      opts.slug = (await rl.question("Slug: ")).trim();
    }
    const defaultTitle = slugToTitle(opts.slug);
    const titleAns = (await rl.question(`Title [${defaultTitle}]: `)).trim();
    opts.title = titleAns || defaultTitle;

    opts.description = (await rl.question("Description (optional): ")).trim();

    const pdfAns = (await rl.question("Export PDF? [y/N]: ")).trim().toLowerCase();
    opts.pdf = pdfAns === "y" || pdfAns === "yes";

    const draftAns = (await rl.question("Hide from homepage (draft)? [y/N]: ")).trim().toLowerCase();
    opts.hidden = draftAns === "y" || draftAns === "yes";
  } finally {
    rl.close();
  }
}

const opts = parseArgs(process.argv.slice(2));
if (!opts.slug) {
  await promptMissing(opts);
}

const slug = opts.slug.trim().toLowerCase();
if (!/^[a-z0-9][a-z0-9-]*$/.test(slug)) {
  console.error(`Invalid slug "${opts.slug}". Use lowercase letters, numbers, and hyphens.`);
  process.exit(1);
}

const title = opts.title.trim() || slugToTitle(slug);
const description = opts.description.trim();

const srcPath = path.join(ROOT, "src", `${slug}.typ`);
if (fs.existsSync(srcPath)) {
  console.error(`File already exists: src/${slug}.typ`);
  process.exit(1);
}

const pagesPath = path.join(ROOT, "pages.json");
const pages = JSON.parse(fs.readFileSync(pagesPath, "utf8"));
if (!opts.noIndex && pages.some((p) => p.path === slug)) {
  console.error(`Entry already exists in pages.json for "${slug}"`);
  process.exit(1);
}

const now = new Date();
const year = now.getFullYear();
const month = now.getMonth() + 1;
const day = now.getDate();
const isoDate = `${year}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}`;

const typstContent = `#import "../template.typ": blog-post, callout, canvas, diagram, hscroll, theme

#show: blog-post.with(
  title: "${escapeTypstString(title)}",
  date: datetime(day: ${day}, month: ${month}, year: ${year}),
  description: "${escapeTypstString(description)}",
)

Write your intro here.

= Section
`;

fs.writeFileSync(srcPath, typstContent, "utf8");
console.log(`Created src/${slug}.typ`);

if (!opts.noIndex) {
  const entry = {
    title,
    description,
    path: slug,
    date: isoDate,
    pdf: opts.pdf,
  };
  if (opts.hidden) entry.hidden = true;

  pages.push(entry);
  fs.writeFileSync(pagesPath, JSON.stringify(pages, null, 2) + "\n", "utf8");
  console.log(`Added "${slug}" to pages.json${opts.hidden ? " (hidden draft)" : ""}`);
}

console.log(`\nNext: npm run dev -- ${slug}`);
