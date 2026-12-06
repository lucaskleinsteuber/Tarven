import test from "node:test";
import assert from "node:assert/strict";
import { createCatalogView } from "../../src/Tarven.Server/WebApp/js/catalog-view.js";
import { openAiTaskStart } from "../../src/Tarven.Server/WebApp/js/ai-task-start.js";
import { h } from "../../src/Tarven.Server/WebApp/js/dom.js";
import {
  canGiveAiTasks, aiTaskPreferredLanguage, aiTaskTranslationTarget, aiTaskCanStart, aiTaskStartRequest, aiTaskQueued,
} from "../../src/Tarven.Server/WebApp/js/logic.js";
import { installDOM, all, button, flush, deferred } from "./dom-fixture.mjs";

const movie = { id: "film", kind: "movie", title: "Invented Film", availability: "available" };
const series = { id: "show", kind: "series", title: "Invented Show", availability: "available" };
const labels = (root) => all(root).filter((node) => node.tagName === "BUTTON").map((node) => node.textContent);
const select = (root, label) => all(root).find((node) => node.tagName === "SELECT" && node.getAttribute("aria-label") === label);
const box = (root, label) => all(root).find((node) => node.tagName === "INPUT" && node.getAttribute("aria-label") === label);
const change = (node, value) => {
  if (typeof value === "boolean") node.checked = value; else node.value = value;
  node.dispatchEvent(new Event("change"));
};
const texts = (root) => all(root).map((node) => node.text).filter(Boolean);

test("only owners and administrators of a server with tasks may give titles subtitles with AI", () => {
  assert.equal(canGiveAiTasks({ role: "owner" }, ["ai-tasks-v1"]), true);
  assert.equal(canGiveAiTasks({ role: "admin" }, ["ai-tasks-v1"]), true);
  assert.equal(canGiveAiTasks({ role: "user" }, ["ai-tasks-v1"]), false);
  assert.equal(canGiveAiTasks({ role: "owner" }, []), false);
  assert.equal(canGiveAiTasks({ role: "owner" }, undefined), false);
});

test("Into never starts at the same language as From, and the request leaves out what does not apply", () => {
  assert.equal(aiTaskPreferredLanguage("de-DE"), "de");
  assert.equal(aiTaskPreferredLanguage("xx"), "en");
  assert.equal(aiTaskTranslationTarget("de", "en"), "de");
  assert.equal(aiTaskTranslationTarget("en", "en"), "de");
  assert.equal(aiTaskTranslationTarget("de", "de"), "en");
  assert.equal(aiTaskCanStart({ kind: "translate", anySource: false, source: "en", language: "en" }), false);
  assert.equal(aiTaskCanStart({ kind: "translate", anySource: true, source: "en", language: "en" }), true);
  assert.equal(aiTaskCanStart({ kind: "speech", anySource: false, source: "en", language: "en" }), true);
  assert.deepEqual(aiTaskStartRequest({ mediaId: "show", kind: "translate", language: "de", seasonNumber: 2, anySource: false, source: "en", again: true, quality: "accurate" }),
    { mediaId: "show", kind: "translate", language: "de", seasonNumber: 2, sourceLanguage: "en", includeTitlesWithSubtitles: true, quality: "accurate" });
  assert.equal(aiTaskStartRequest({ mediaId: "film", kind: "translate", language: "de", anySource: true, source: "en", quality: "fast" }).sourceLanguage, null);
  const speech = aiTaskStartRequest({ mediaId: "film", kind: "speech", language: "fr", anySource: false, source: "en", quality: "accurate" });
  assert.equal(speech.sourceLanguage, null);
  assert.equal(speech.quality, "fast");
  assert.equal(speech.seasonNumber, null);
});

test("queued work says where to follow it, and nothing queued says why", () => {
  assert.equal(aiTaskQueued({ queued: 1, skipped: [] }), "Queued. Follow it in Settings › AI Subtitles.");
  assert.equal(aiTaskQueued({ queued: 12, skipped: [] }), "12 titles queued. Follow them in Settings › AI Subtitles.");
  assert.equal(aiTaskQueued({ queued: 0, skipped: [{ title: "Invented Film", reason: "It has German subtitles already." }] }),
    "Nothing was queued: It has German subtitles already.");
  assert.equal(aiTaskQueued({ queued: 0, skipped: [] }), "Nothing was queued.");
});

test("title menus offer Subtitles with AI right after Add to Collection, only where allowed", (t) => {
  installDOM(t);
  let allowed = false;
  const started = [];
  const view = createCatalogView({ api: {}, navigate: () => {}, handleError: () => false, toast: () => {}, onChanged: () => {},
    canGiveAiTasks: () => allowed, startAiTask: (...args) => started.push(args) });
  t.after(() => view.close());
  assert.equal(labels(h("div", {}, view.mediaMenu(movie))).includes("Translate Subtitles…"), false);
  allowed = true;
  const menu = h("div", {}, view.mediaMenu(movie));
  const names = labels(menu);
  assert.equal(names.indexOf("Translate Subtitles…"), names.indexOf("Add to Collection…") + 1);
  assert.equal(names.indexOf("Write Subtitles from Speech…"), names.indexOf("Add to Collection…") + 2);
  assert.ok(texts(menu).includes("Subtitles with AI"));
  // The group stands apart from Add to Favorites, and no two lines follow each other.
  const entries = menu.children;
  const speechIndex = entries.findIndex((node) => node.textContent === "Write Subtitles from Speech…");
  assert.equal(entries[speechIndex + 1].className, "menu-divider");
  assert.equal(entries.some((node, index) => node.className === "menu-divider" && entries[index + 1]?.className === "menu-divider"), false);
  assert.notEqual(entries.at(-1).className, "menu-divider");
  button(menu, "Translate Subtitles…").click();
  button(menu, "Write Subtitles from Speech…").click();
  assert.deepEqual(started, [[movie, null, "translate"], [movie, null, "speech"]]);

  // A season's menu gives that season its subtitles; an episode's season is never sent.
  const season = h("div", {}, view.aiTaskMenu(series, 3));
  assert.ok(texts(season).includes("Subtitles with AI for Season"));
  button(season, "Translate Subtitles…").click();
  button(h("div", {}, view.aiTaskMenu({ ...movie, kind: "episode" }, 2)), "Translate Subtitles…").click();
  assert.deepEqual(started.slice(2).map((call) => call[1]), [3, null]);
  assert.deepEqual(view.aiTaskMenu({ ...movie, kind: "collection" }), []);
});

test("the sheet starts a season's translation and opens AI Subtitles", async (t) => {
  installDOM(t);
  const answer = deferred();
  const sent = [];
  let settingsOpened = 0;
  const sheet = openAiTaskStart({ api: { startAiTask: (body) => { sent.push(body); return answer.promise; } },
    item: series, seasonNumber: 1, kind: "translate", openSettings: () => { settingsOpened++; } });
  const dialog = sheet.dialog;
  assert.ok(texts(dialog).includes("Translate Subtitles"));
  assert.ok(texts(dialog).includes("Invented Show · Season 1"));
  assert.ok(texts(dialog).includes("Each episode waits its turn. The work pauses while anyone watches."));
  assert.notEqual(select(dialog, "Into").value, select(dialog, "From").value);
  const start = button(dialog, "Start");
  assert.equal(start.disabled, false);

  // English into English can't start until any language may be translated.
  change(select(dialog, "Into"), "en");
  assert.equal(start.disabled, true);
  change(box(dialog, "Translate from Any Language"), true);
  assert.equal(select(dialog, "From"), undefined);
  assert.equal(start.disabled, false);
  change(box(dialog, "Also Titles That Have These Subtitles"), true);

  start.click();
  await flush();
  assert.equal(start.textContent, "Starting…");
  answer.resolve({ queued: 2, skipped: [] });
  await flush();
  assert.deepEqual(sent, [{ mediaId: "show", kind: "translate", language: "en", seasonNumber: 1, sourceLanguage: null, includeTitlesWithSubtitles: true, quality: "fast" }]);
  assert.ok(texts(dialog).includes("2 titles queued. Follow them in Settings › AI Subtitles."));
  assert.equal(start.textContent, "Done");
  assert.equal(button(dialog, "Cancel").hidden, true);
  button(dialog, "Open AI Subtitles").click();
  assert.equal(settingsOpened, 1);
  assert.equal(dialog.open, false);
});

test("speech asks only for the spoken language, and a refusal stays in the sheet", async (t) => {
  installDOM(t);
  const sheet = openAiTaskStart({ api: { startAiTask: async () => { throw new Error("Only the owner can do that."); } },
    item: movie, kind: "speech", openSettings: () => {} });
  const dialog = sheet.dialog;
  assert.ok(texts(dialog).includes("Subtitles from Speech"));
  assert.ok(texts(dialog).includes("The work waits its turn and pauses while anyone watches."));
  assert.ok(select(dialog, "Spoken Language"));
  assert.equal(select(dialog, "From"), undefined);
  assert.equal(select(dialog, "Quality"), undefined);
  assert.ok(box(dialog, "Also Titles That Have These Subtitles"));
  button(dialog, "Start").click();
  await flush();
  assert.ok(texts(dialog).includes("Only the owner can do that."));
  assert.equal(button(dialog, "Start").disabled, false);
  assert.equal(dialog.open, true);
  sheet.close();
});
