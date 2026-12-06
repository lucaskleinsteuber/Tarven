// A title menu's Subtitles with AI › Translate Subtitles… or Write Subtitles from Speech… ("ai-tasks-v1"),
// as the Mac's AITaskStartSheet: for a movie, an episode, a season or a whole series. The work waits
// its turn on the server and is followed in Settings › AI Subtitles.

import { h, clear } from "./dom.js";
import { openSheet } from "./sheet.js";
import {
  PLAYBACK_LANGUAGES, seasonTitle, aiTaskPreferredLanguage, aiTaskTranslationTarget, aiTaskCanStart, aiTaskStartRequest, aiTaskQueued,
} from "./logic.js";

/** Opens the sheet; `openSettings` shows Settings › AI Subtitles. */
export function openAiTaskStart({ api, item, seasonNumber = null, kind, openSettings }) {
  const translate = kind === "translate";
  const choice = {
    kind, anySource: false, source: "en", again: false, quality: "fast",
    language: aiTaskPreferredLanguage(),
  };
  if (translate) choice.language = aiTaskTranslationTarget(choice.language, choice.source);
  const form = h("div", { class: "sheet-stack" });
  let queued = null;
  let sheet = null;

  const languages = (label, value, onChange) => {
    const select = h("select", { class: "select", "aria-label": label },
      PLAYBACK_LANGUAGES.map(([code, name]) => h("option", { value: code, selected: code === value }, name)));
    select.value = value;
    select.addEventListener("change", () => { onChange(select.value); update(); });
    return h("label", { class: "field" }, h("span", {}, label), select);
  };
  const toggle = (label, value, onChange) => {
    const box = h("input", { type: "checkbox", class: "switch", checked: value, "aria-label": label });
    box.addEventListener("change", () => onChange(box.checked));
    return h("label", { class: "inline-control" }, box, h("span", {}, label));
  };
  const note = (text) => h("p", { class: "muted small" }, text);

  function render() {
    clear(form);
    if (queued) {
      const open = h("button", { type: "button", class: "secondary-button", onclick: () => { sheet?.close(); openSettings?.(); } }, "Open AI Subtitles");
      form.append(h("p", { role: "status" }, aiTaskQueued(queued)), h("div", { class: "button-row" }, open));
    } else {
      if (translate) {
        form.append(toggle("Translate from Any Language", choice.anySource, (value) => { choice.anySource = value; render(); }));
        if (!choice.anySource) form.append(languages("From", choice.source, (value) => { choice.source = value; }));
        form.append(languages("Into", choice.language, (value) => { choice.language = value; }));
        const quality = h("select", { class: "select", "aria-label": "Quality" },
          h("option", { value: "fast", selected: choice.quality === "fast" }, "Fast"),
          h("option", { value: "accurate", selected: choice.quality === "accurate" }, "Accurate"));
        quality.value = choice.quality;
        quality.addEventListener("change", () => { choice.quality = quality.value; });
        form.append(h("label", { class: "field" }, h("span", {}, "Quality"), quality,
          h("span", { class: "muted small" }, "Accurate keeps names and forms of address the same, at about half the speed.")),
        note("Uses the title's own subtitles in that language, full ones before forced or hearing-impaired ones."));
      } else {
        form.append(languages("Spoken Language", choice.language, (value) => { choice.language = value; }));
      }
      form.append(toggle("Also Titles That Have These Subtitles", choice.again, (value) => { choice.again = value; }),
        note(item.kind === "series" || seasonNumber != null
          ? "Each episode waits its turn. The work pauses while anyone watches."
          : "The work waits its turn and pauses while anyone watches."));
    }
    update();
  }

  const footButtons = () => [...(sheet?.dialog.querySelectorAll("button") ?? [])];
  function update() {
    const primary = footButtons().find((button) => button.getAttribute("type") === "submit");
    const cancel = footButtons().find((button) => button.textContent === "Cancel");
    if (primary) {
      primary.textContent = queued ? "Done" : "Start";
      primary.disabled = !queued && !aiTaskCanStart(choice);
    }
    if (cancel) cancel.hidden = Boolean(queued);
  }

  sheet = openSheet({
    symbol: "sparkle",
    title: translate ? "Translate Subtitles" : "Subtitles from Speech",
    subtitle: seasonNumber != null ? `${item.title} · ${seasonTitle(seasonNumber)}` : item.title,
    primary: "Start",
    body: [form],
    onPrimary: async ({ setError }) => {
      if (queued) return true;
      if (!aiTaskCanStart(choice)) { setError("Choose two different languages."); return false; }
      const primary = footButtons().find((button) => button.getAttribute("type") === "submit");
      if (primary) primary.textContent = "Starting…";
      try {
        queued = await api.startAiTask(aiTaskStartRequest({ ...choice, mediaId: item.id, seasonNumber }));
      } finally {
        render();
      }
      return false;
    },
  });
  render();
  return sheet;
}
