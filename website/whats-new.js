// What's New: every release of every app from GitHub's release list, newest first. Notes are
// put in as text only, never as HTML.
import { groupReleases, productNames, dateText, releasesApi, releasesPage } from "./releases.mjs";

const cacheKey = "tarven.website.releases";

async function loadReleases() {
  try {
    const cached = JSON.parse(sessionStorage.getItem(cacheKey) ?? "null");
    if (cached && Date.now() - cached.at < 10 * 60_000) return cached.releases;
  } catch {
    // A damaged cache entry is fetched again.
  }
  const response = await fetch(releasesApi, { headers: { Accept: "application/vnd.github+json" } });
  if (!response.ok) throw new Error(`GitHub answered ${response.status}`);
  const releases = await response.json();
  try { sessionStorage.setItem(cacheKey, JSON.stringify({ at: Date.now(), releases })); } catch { /* Fetched again next time. */ }
  return releases;
}

function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (className) node.className = className;
  return node;
}

async function show() {
  const place = document.querySelector("[data-releases]");
  try {
    const groups = groupReleases(await loadReleases());
    const sections = [];
    for (const [product, releases] of Object.entries(groups)) {
      if (!releases.length) continue;
      const section = element("section");
      section.append(element("h2", productNames[product]));
      for (const release of releases.slice(0, 20)) {
        const article = element("article", null, "release");
        const title = element("h3", `${release.version} (${release.build})`);
        if (release.beta) title.append(" ", element("span", "Beta", "tag"));
        const link = element("a", "On GitHub");
        link.href = release.page;
        const meta = element("p", dateText(release.date), "note");
        meta.append(" · ", link);
        const notes = element("ul");
        for (const line of release.notes) notes.append(element("li", line));
        article.append(title, meta, notes);
        section.append(article);
      }
      sections.push(section);
    }
    place.replaceChildren(...sections);
  } catch {
    const link = element("a", "the releases page");
    link.href = releasesPage;
    const note = element("p", "The release list couldn't be loaded from GitHub. See ", "note");
    note.append(link, ".");
    place.replaceChildren(note);
  }
}

show();
