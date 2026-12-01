// The page stays still while another device plays something (owner feedback 30.11.2026): which
// pages follow which change, and how only the marked parts are put in. Invented titles only.
import test from "node:test";
import assert from "node:assert/strict";
import * as logic from "../../src/Tarven.Server/WebApp/js/logic.js";
import { TestNode, installDOM } from "./dom-fixture.mjs";

const progress = { changedAreas: ["userState"], resetRequired: false };
const scanned = { changedAreas: ["catalog"], resetRequired: false };

test("progress never builds a page again; library changes build only library pages", () => {
  assert.equal(logic.syncRefreshKind(progress, "person"), "parts");
  assert.equal(logic.syncRefreshKind(progress, "title"), "parts");
  assert.equal(logic.syncRefreshKind(progress, "home"), "parts");
  assert.equal(logic.syncRefreshKind(progress, "library"), "none");
  assert.equal(logic.syncRefreshKind(progress, "settings"), "none");
  assert.equal(logic.syncRefreshKind(progress, "history"), "none");
  assert.equal(logic.syncRefreshKind(progress, "wishes"), "page");
  assert.equal(logic.syncRefreshKind(scanned, "library"), "page");
  assert.equal(logic.syncRefreshKind(scanned, "statistics"), "none");
  assert.equal(logic.syncRefreshKind(scanned, "settings"), "none");
  assert.equal(logic.syncRefreshKind({ changedAreas: ["libraries"] }, "settings"), "page");
  assert.equal(logic.syncRefreshKind({ changedAreas: [], resetRequired: true }, "home"), "page");
  assert.equal(logic.syncRefreshKind({ changedAreas: [] }, "home"), "none");
  assert.equal(logic.strongerRefresh("parts", "page"), "page");
  assert.equal(logic.strongerRefresh("page", "parts"), "page");
  assert.equal(logic.strongerRefresh(null, "parts"), "parts");
});

function node(tag, attributes = {}, ...children) {
  const element = new TestNode(tag);
  for (const [key, value] of Object.entries(attributes)) element.setAttribute(key, value);
  element.append(...children);
  return element;
}

function page(sig, { cards = ["a", "b"], bio = false } = {}) {
  const more = node("button", { "data-keep": "biography", "aria-expanded": "false" });
  more.addEventListener("click", () => more.setAttribute("aria-expanded", more.getAttribute("aria-expanded") === "true" ? "false" : "true"));
  if (bio) more.setAttribute("aria-expanded", "true");
  return node("main", {},
    node("section", { class: "about" }, more),
    node("div", { "data-live-list": "continue" }, ...cards.map((id) => node("div", { "data-live": `continue:${id}`, "data-live-sig": id === "a" ? sig : "same" }))),
    node("details", {}));
}

test("a progress change replaces only the card whose progress moved", (t) => {
  installDOM(t);
  const shown = page("10");
  const about = shown.children[0];
  const untouched = shown.children[1].children[1];
  const fresh = page("20");
  assert.equal(logic.applyLiveParts(shown, fresh), "patched");
  assert.equal(shown.children[0], about, "the biography's section stays the same element");
  assert.equal(shown.children[1].children[0].getAttribute("data-live-sig"), "20");
  assert.equal(shown.children[1].children[1], untouched);
  assert.equal(logic.applyLiveParts(shown, page("20")), "same");
});

test("a list that gained a title asks for the page to be built again", (t) => {
  installDOM(t);
  assert.equal(logic.applyLiveParts(page("10"), page("10", { cards: ["c", "a", "b"] })), "structure");
});

test("open disclosures and an expanded biography survive a page built again", (t) => {
  installDOM(t);
  const before = page("10", { bio: true });
  before.children[2].open = true;
  const saved = logic.keptUiState(before);
  assert.deepEqual(saved, { details: ["#0"], kept: ["biography"] });
  const after = page("10");
  logic.restoreUiState(after, saved);
  assert.equal(after.children[2].open, true);
  assert.equal(after.children[0].children[0].getAttribute("aria-expanded"), "true");
});

test("a card's fingerprint changes with progress, favorite and watched state only", () => {
  const item = { id: "x", title: "Invented", progress: { positionMilliseconds: 600000, durationMilliseconds: 6000000 }, watchState: "inProgress" };
  assert.equal(logic.liveCardSignature(item), logic.liveCardSignature({ ...item, overview: "new" }));
  assert.notEqual(logic.liveCardSignature(item), logic.liveCardSignature({ ...item, progress: { positionMilliseconds: 900000, durationMilliseconds: 6000000 } }));
  assert.notEqual(logic.liveCardSignature(item), logic.liveCardSignature({ ...item, isFavorite: true }));
});

test("Cast and Crew is found by name or role, 50 at a time", () => {
  const list = [{ name: "Mara Quill", character: "Captain" }, { name: "Ivo Brandt", job: "Director", department: "Directing" }, { name: "Lena Hart", character: "Quill's Sister" }];
  assert.deepEqual(logic.matchingCredits(list, ""), [0, 1, 2]);
  assert.deepEqual(logic.matchingCredits(list, "QUILL"), [0, 2]);
  assert.deepEqual(logic.matchingCredits(list, "director"), [1]);
  assert.equal(logic.CREDIT_PAGE, 50);
});

test("sidebar and Home choices follow the profile and keep other apps' places", () => {
  const general = logic.normalizeGeneralPreferences(null);
  // The Mac hid History and Statistics and moved TV Shows first; Downloads is unknown here.
  const fromMac = logic.generalFromProfile(general, { sidebarHidden: ["history", "statistics", "downloads"], sidebarOrder: ["home", "tvShows", "library", "downloads"], continueWatchingMonths: 3, startScreen: "series" });
  assert.deepEqual(fromMac.hiddenPlaces, ["history", "statistics"]);
  assert.equal(fromMac.sectionOrder[0], "shows");
  assert.equal(fromMac.continueWatchingMonths, 3);
  assert.equal(fromMac.defaultStartScreen, "shows");
  // Showing History again keeps Downloads hidden for the Mac.
  const shown = { ...fromMac, hiddenPlaces: ["statistics"] };
  const change = logic.profilePreferenceChange(fromMac, shown, { sidebarHidden: ["history", "statistics", "downloads"] });
  assert.deepEqual(Object.keys(change), ["sidebarHidden"]);
  assert.deepEqual(change.sidebarHidden.sort(), ["downloads", "statistics"]);
  // Moving a section keeps other apps' places in their slots.
  const moved = { ...fromMac, sectionOrder: logic.moveItem(fromMac.sectionOrder, fromMac.sectionOrder.indexOf("library"), Math.max(0, fromMac.sectionOrder.indexOf("library") - 1)) };
  const order = logic.profilePreferenceChange(fromMac, moved, { sidebarOrder: ["home", "tvShows", "library", "downloads"] }).sidebarOrder;
  assert.equal(order[0], "home");
  assert.equal(order[1], "library");
  assert.ok(order.includes("downloads"));
  assert.deepEqual(logic.profilePreferenceChange(fromMac, fromMac, {}), {});
});
