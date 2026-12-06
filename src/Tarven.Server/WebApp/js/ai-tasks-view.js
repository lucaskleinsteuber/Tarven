// Settings › AI Subtitles › Tasks ("ai-tasks-v1"), as on the Mac: the titles waiting for subtitles
// from speech or a translation, Pause All, and for the owner the rules for new titles.

import { h, clear } from "./dom.js";
import { openSheet } from "./sheet.js";
import {
  keepsPolling, PLAYBACK_LANGUAGES, aiTaskActive, aiTaskWhat, aiTaskState, aiTaskDetail, aiTaskWorker, aiTaskRuleText,
} from "./logic.js";

const MAX_RULES = 10;

export function aiTasksSection({ api, section, owner }) {
  const body = h("div", { class: "settings-rows" }, h("p", { class: "muted small" }, "Loading…"));
  const rulesBody = h("div", { class: "settings-rows" });
  const message = h("p", { class: "muted small", role: "status", "aria-live": "polite" });
  const element = section("Tasks", "sparkle",
    "Give a movie, a season or a whole series subtitles from its speech or a translation: open its menu and choose Subtitles with AI. Each title waits its turn here and pauses while anyone watches.",
    body, owner ? rulesBody : null, message);
  let tasks = null;
  let rules = null;

  const act = async (work) => {
    try { await work(); message.textContent = ""; } catch (error) { message.textContent = error.message; }
  };
  const load = async () => {
    try { tasks = await api.aiTasks(); message.textContent = ""; } catch (error) { message.textContent = error.message; }
    render();
  };

  function render() {
    clear(body);
    if (!tasks) return;
    const pause = h("button", { type: "button", class: "secondary-button",
      onclick: () => act(async () => { tasks = await api.setAiTasksPaused(!tasks.paused); render(); }) },
    tasks.paused ? "Resume" : "Pause All");
    body.append(h("div", { class: "settings-row" },
      h("div", { class: "settings-label" }, h("div", { class: "muted small" },
        `Speech: ${aiTaskWorker(tasks.speechWorker)} · Translation: ${aiTaskWorker(tasks.translationWorker)}`)),
      h("div", { class: "settings-control" }, pause)));
    if (tasks.paused) body.append(h("p", { class: "setup-advice small" }, "Paused: nothing is worked on until you choose Resume."));
    if (tasks.preparing > 0) body.append(h("p", { class: "muted small" }, tasks.preparing === 1 ? "Looking at 1 title…" : `Looking at ${tasks.preparing} titles…`));
    const items = tasks.items ?? [];
    if (!items.length && !tasks.preparing) body.append(h("p", { class: "muted small" }, "Nothing to do right now."));
    if (items.some((item) => !aiTaskActive(item))) {
      body.append(h("div", { class: "button-row" }, h("button", { type: "button", class: "secondary-button",
        onclick: () => act(async () => {
          for (const item of items.filter((entry) => !aiTaskActive(entry))) await api.cancelAiTask(item.mediaId, item.kind).catch(() => {});
          await load();
        }) }, "Clear Finished")));
    }
    for (const item of items) {
      const active = aiTaskActive(item);
      const detail = aiTaskDetail(item);
      body.append(h("div", { class: "settings-card small" },
        h("div", { class: "settings-card-main" },
          h("div", { class: "settings-card-title" }, h("span", {}, item.title), h("span", { class: "muted small" }, aiTaskWhat(item))),
          item.state === "working" || item.state === "saving"
            ? h("progress", { class: "segments-progress", max: "1", value: String(Math.min(Math.max(Number(item.progress) || 0, 0), 1)) }) : null,
          detail ? h("div", { class: item.state === "failed" ? "error-text small" : "muted small" }, detail) : null),
        h("div", { class: "settings-card-actions" },
          h("span", { class: "settings-value" }, aiTaskState(item)),
          h("button", { type: "button", class: "secondary-button", "aria-label": `${active ? "Stop" : "Remove"} ${item.title}`,
            onclick: () => act(async () => { await api.cancelAiTask(item.mediaId, item.kind); await load(); }) },
          active ? "Stop" : "Remove"))));
    }
  }

  function renderRules() {
    clear(rulesBody);
    const list = rules?.rules ?? [];
    rulesBody.append(h("div", { class: "settings-row" },
      h("div", { class: "settings-label" }, h("div", {}, "For New Titles"),
        h("div", { class: "muted small" }, "Rules give movies and episodes that arrive from now on their subtitles by themselves.")),
      h("div", { class: "settings-control" }, h("button", { type: "button", class: "secondary-button", disabled: list.length >= MAX_RULES,
        onclick: () => addRule(list) }, "Add Rule…"))));
    list.forEach((rule, index) => rulesBody.append(h("div", { class: "settings-row" },
      h("div", { class: "settings-label" }, h("div", {}, aiTaskRuleText(rule))),
      h("div", { class: "settings-control" }, h("button", { type: "button", class: "secondary-button", "aria-label": "Remove This Rule",
        onclick: () => act(async () => { rules = await api.saveAiTaskRules(list.filter((_, other) => other !== index)); renderRules(); }) }, "Remove")))));
  }

  function addRule(list) {
    const preferred = (globalThis.navigator?.language ?? "en").slice(0, 2);
    const languages = (current) => h("select", { class: "select" },
      PLAYBACK_LANGUAGES.map(([code, name]) => h("option", { value: code, selected: code === current }, name)));
    const kind = h("select", { class: "select", "aria-label": "Do" },
      h("option", { value: "translate" }, "Translate Subtitles"), h("option", { value: "speech" }, "Write Subtitles from Speech"));
    const source = languages("en");
    const target = languages(PLAYBACK_LANGUAGES.some(([code]) => code === preferred) ? preferred : "en");
    const quality = h("select", { class: "select", "aria-label": "Quality" },
      h("option", { value: "fast" }, "Fast"), h("option", { value: "accurate" }, "Accurate"));
    const movies = h("input", { type: "checkbox", class: "switch", checked: true, "aria-label": "New Movies" });
    const episodes = h("input", { type: "checkbox", class: "switch", checked: true, "aria-label": "New Episodes" });
    const field = (label, control, note) => h("label", { class: "field" }, h("span", {}, label), control, note ? h("span", { class: "muted small" }, note) : null);
    const translateFields = h("div", {},
      field("From", source), field("Quality", quality, "Accurate keeps names and forms of address the same, at about half the speed."));
    const targetLabel = h("span", {}, "Into");
    const showKind = () => {
      translateFields.hidden = kind.value !== "translate";
      targetLabel.textContent = kind.value === "translate" ? "Into" : "Spoken Language";
    };
    kind.addEventListener("change", showKind);
    showKind();
    openSheet({
      symbol: "sparkle", title: "Add Rule", subtitle: "Subtitles for movies and episodes that arrive from now on.", primary: "Add Rule",
      body: [field("Do", kind), translateFields, h("label", { class: "field" }, targetLabel, target),
        h("label", { class: "inline-control" }, movies, h("span", {}, "New Movies")),
        h("label", { class: "inline-control" }, episodes, h("span", {}, "New Episodes")),
        h("p", { class: "muted small" }, "Titles that have subtitles in that language already are left out.")],
      onPrimary: async ({ setError }) => {
        const translate = kind.value === "translate";
        if (!movies.checked && !episodes.checked) { setError("Choose new movies, new episodes or both."); return false; }
        if (translate && source.value === target.value) { setError("Choose two different languages."); return false; }
        rules = await api.saveAiTaskRules([...list, { kind: kind.value, language: target.value, sourceLanguage: translate ? source.value : null,
          movies: movies.checked, episodes: episodes.checked, quality: translate ? quality.value : "fast" }]);
        renderRules();
        return true;
      },
    });
  }

  const startedAt = Date.now();
  let everConnected = false;
  const polling = () => {
    everConnected ||= element.isConnected;
    return keepsPolling({ connected: element.isConnected, everConnected, startedAt, now: Date.now() });
  };
  // Quicker while something is worked on, so the bar moves; a hidden tab asks nothing.
  const tick = async () => {
    if (!polling()) return;
    if (!globalThis.document?.hidden) await load();
    const busy = tasks && (tasks.preparing > 0 || (tasks.items ?? []).some(aiTaskActive));
    if (polling()) setTimeout(tick, busy ? 2000 : 15000);
  };
  tick();
  if (owner) api.aiTaskRules().then((value) => { rules = value; renderRules(); }, (error) => { message.textContent = error.message; });
  return element;
}
