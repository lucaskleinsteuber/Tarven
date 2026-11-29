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
