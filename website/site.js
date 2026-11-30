import { pickReleases, label, releasesApi, releasesPage, newestRelease, productNames, dateText } from "./releases.mjs";

const cacheKey = "tarven.website.releases";
const cacheMinutes = 10;

async function loadReleases() {
  try {
    const cached = JSON.parse(sessionStorage.getItem(cacheKey) ?? "null");
    if (cached && Date.now() - cached.at < cacheMinutes * 60_000) return cached.releases;
  } catch {
    // A damaged cache entry is fetched again.
  }
  const response = await fetch(releasesApi, { headers: { Accept: "application/vnd.github+json" } });
  if (!response.ok) throw new Error(`GitHub answered ${response.status}`);
  const releases = await response.json();
  try {
    sessionStorage.setItem(cacheKey, JSON.stringify({ at: Date.now(), releases }));
  } catch {
    // Without storage the list is simply fetched on every visit.
  }
  return releases;
}

function fill(picked) {
  for (const product of document.querySelectorAll("[data-product]")) {
    const release = picked[product.dataset.product];
    const version = product.querySelector("[data-version]");
    if (!release) {
      version.textContent = "No download yet. See all releases.";
      continue;
    }
    version.textContent = label(release);
    if (release.newerBeta) {
      version.append(document.createElement("br"), `Newer beta: ${release.newerBeta.version} (${release.newerBeta.build})`);
    }
    for (const link of product.querySelectorAll("[data-asset]")) {
      const url = release.assets[link.dataset.asset];
      link.href = url ?? release.page;
    }
  }
}

/** The newest release of any app, on the home page; its notes are shown as text only. */
function showLatest(releases) {
  const place = document.querySelector("[data-latest]");
  if (!place) return;
  const latest = newestRelease(releases);
  if (!latest) return;
  const heading = document.createElement("h3");
  heading.textContent = `${productNames[latest.product]} ${latest.version}${latest.beta ? " (beta)" : ""}`;
  const when = document.createElement("p");
  when.className = "note";
  when.textContent = dateText(latest.date);
  const list = document.createElement("ul");
  for (const line of latest.notes.slice(0, 5)) {
    const item = document.createElement("li");
    item.textContent = line;
    list.append(item);
  }
  place.replaceChildren(heading, when, list);
}

async function showReleases() {
  const status = document.querySelector("[data-status]");
  try {
    const releases = await loadReleases();
    fill(pickReleases(releases));
    showLatest(releases);
    status.hidden = true;
  } catch {
    status.textContent = "The newest versions couldn't be loaded from GitHub. The download links open the releases page instead.";
    for (const link of document.querySelectorAll("[data-asset]")) link.href = releasesPage;
  }
}

for (const button of document.querySelectorAll("[data-copy]")) {
  button.addEventListener("click", async () => {
    const text = document.getElementById(button.dataset.copy).textContent;
    try {
      await navigator.clipboard.writeText(text);
      button.textContent = "Copied";
    } catch {
      button.textContent = "Select and copy";
    }
    setTimeout(() => { button.textContent = "Copy"; }, 2000);
  });
}

showReleases();
