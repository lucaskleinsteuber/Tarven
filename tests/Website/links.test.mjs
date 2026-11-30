// Every page's links, pictures, styles and scripts point to files of the site, and nothing is
// loaded from another site (owner, 28.11.2026: only the release list comes from GitHub).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, existsSync, statSync } from "node:fs";
import { join, dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const site = resolve(dirname(fileURLToPath(import.meta.url)), "../../website");

function pages(folder = site) {
  return readdirSync(folder).flatMap((name) => {
    const path = join(folder, name);
    if (statSync(path).isDirectory()) return pages(path);
    return name.endsWith(".html") ? [path] : [];
  });
}

test("every link inside the site leads to a page, section or file that exists", () => {
  const all = pages();
  assert.ok(all.length >= 18, `${all.length} pages`);
  for (const page of all) {
    const text = readFileSync(page, "utf8");
    for (const [, attribute, value] of text.matchAll(/\s(href|src)="([^"]+)"/g)) {
      if (/^(https?:|mailto:)/.test(value)) {
        assert.equal(attribute, "href", `${page}: ${value} is loaded from another site`);
        continue;
      }
      const [path, anchor] = value.split("#");
      const target = path ? resolve(dirname(page), path) : page;
      assert.ok(existsSync(target), `${page}: ${value}`);
      if (anchor && target.endsWith(".html")) {
        assert.ok(readFileSync(target, "utf8").includes(`id="${anchor}"`), `${page}: #${anchor} missing in ${path || "this page"}`);
      }
    }
  }
});

test("the site holds no personal data", () => {
  for (const page of pages()) {
    const text = readFileSync(page, "utf8");
    assert.doesNotMatch(text, /@[a-z0-9-]+\.[a-z]{2,}/i, `${page} holds an email address`);
  }
});
