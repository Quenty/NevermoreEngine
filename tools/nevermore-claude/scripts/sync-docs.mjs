#!/usr/bin/env node
/**
 * Copies the repo docs that the skills link to into this plugin's `docs/`
 * folder, so the links work wherever the plugin is installed.
 *
 * Consumer repos install this plugin through a sparse checkout of
 * `tools/nevermore-claude` only, so the repo's `docs/` folder never reaches
 * them. Skills link into the plugin's own `docs/` instead, for example
 * `../../docs/conventions/luau/index.md`, and this script copies each linked
 * page from the repo's `docs/`. Nothing needs listing: every page a skill links
 * to is copied, and only those.
 *
 * In a copied page, a link to another copied page stays relative. Every other
 * link is rewritten to an absolute URL, so nothing points at a file the plugin
 * doesn't have.
 *
 * It runs as this package's `build` script, so building the tools refreshes the
 * copies. In CI (where `CI=true`) it only checks, and fails the build if a copy
 * is missing, stale or extra, so a docs change can't merge without its copy.
 *
 * Usage:
 *   node scripts/sync-docs.mjs          write the copies (check only in CI)
 *   node scripts/sync-docs.mjs --check  exit 1 if any copy is out of date
 */

import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, posix, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const pluginRoot = resolve(here, "..");
const skillsRoot = join(pluginRoot, "skills");
const outRoot = join(pluginRoot, "docs");
const repoRoot = resolve(pluginRoot, "..", "..");
const repoDocsRoot = join(repoRoot, "docs");

const REPO_URL = "https://github.com/Quenty/NevermoreEngine/blob/main/";
const SITE_URL = "https://quenty.github.io/NevermoreEngine";

// Matches a fenced code block, an inline code span, or a link. Code comes first in the alternation
// so a link-shaped example inside code is consumed as code and left alone; only group 4 is a link.
const CODE_OR_LINK = /(^ *(`{3,}|~{3,})[^\n]*\n[\s\S]*?^ *\2[^\n]*$)|(`+)[^\n]*?\3|\]\(([^)\s]+)\)/gm;

function findLinks(text) {
  return [...text.matchAll(CODE_OR_LINK)].map((match) => match[4]).filter((target) => target !== undefined);
}

function replaceLinks(text, replacer) {
  return text.replace(CODE_OR_LINK, (match, _fence, _fenceChars, _ticks, target) =>
    target === undefined ? match : replacer(match, target)
  );
}

function toPosix(path) {
  return path.split(sep).join("/");
}

function listFiles(dir) {
  if (!existsSync(dir)) {
    return [];
  }
  const results = [];
  for (const name of readdirSync(dir)) {
    const full = join(dir, name);
    if (statSync(full).isDirectory()) {
      results.push(...listFiles(full));
    } else {
      results.push(full);
    }
  }
  return results;
}

function isRelative(target) {
  return !/^[a-z]+:/i.test(target) && !target.startsWith("#") && !target.startsWith("/");
}

// Doc paths (relative to docs/) that the skills link to.
function findLinkedDocs() {
  const linked = new Set();
  for (const file of listFiles(skillsRoot).filter((name) => name.endsWith(".md"))) {
    for (const target of findLinks(readFileSync(file, "utf8").replace(/\r\n/g, "\n"))) {
      if (!isRelative(target)) {
        continue;
      }
      const absolute = resolve(dirname(file), target.split("#")[0]);
      const docPath = toPosix(relative(outRoot, absolute));
      if (docPath.startsWith("..") || !docPath.endsWith(".md")) {
        continue;
      }
      if (!existsSync(join(repoDocsRoot, docPath))) {
        throw new Error(`${toPosix(relative(pluginRoot, file))} links to docs/${docPath}, which doesn't exist`);
      }
      linked.add(docPath);
    }
  }
  return linked;
}

function render(docPath, linked) {
  const source = readFileSync(join(repoDocsRoot, docPath), "utf8").replace(/\r\n/g, "\n");
  const docDir = posix.dirname(docPath);

  const body = replaceLinks(source, (match, target) => {
    if (/^[a-z]+:/i.test(target) || target.startsWith("#")) {
      return match;
    }
    if (target.startsWith("/")) {
      return `](${SITE_URL}${target})`;
    }
    const [path, anchor] = target.split("#");
    const suffix = anchor ? `#${anchor}` : "";
    const resolved = posix.normalize(posix.join(docDir, path));
    if (linked.has(resolved)) {
      return match;
    }
    return `](${REPO_URL}${posix.normalize(posix.join("docs", resolved))}${suffix})`;
  });

  const banner = `<!-- Copied from docs/${docPath} by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->\n`;
  const frontmatter = body.match(/^---\n[\s\S]*?\n---\n/);
  return frontmatter ? frontmatter[0] + banner + body.slice(frontmatter[0].length) : banner + body;
}

const check = process.argv.includes("--check") || process.env.CI === "true";
const linked = findLinkedDocs();
const expected = new Map([...linked].map((docPath) => [docPath, render(docPath, linked)]));
const problems = [];

for (const [docPath, content] of expected) {
  const target = join(outRoot, docPath);
  const current = existsSync(target) ? readFileSync(target, "utf8").replace(/\r\n/g, "\n") : undefined;
  if (current === content) {
    continue;
  }
  if (check) {
    problems.push(`${current === undefined ? "missing" : "stale"}: docs/${docPath}`);
  } else {
    mkdirSync(dirname(target), { recursive: true });
    writeFileSync(target, content);
  }
}

for (const file of listFiles(outRoot)) {
  const docPath = toPosix(relative(outRoot, file));
  if (expected.has(docPath)) {
    continue;
  }
  if (check) {
    problems.push(`extra: docs/${docPath}`);
  } else {
    rmSync(file);
  }
}

if (problems.length > 0) {
  console.error("The plugin's copies of the docs are out of date:");
  for (const problem of problems) {
    console.error(`  ${problem}`);
  }
  console.error("Run `npm run build` in tools/nevermore-claude and commit the result.");
  process.exit(1);
}
