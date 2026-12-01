// Setting up a new server, step by step, right after the owner and the PIN: who watches, the
// media, power and updates, languages and AI subtitles. Each step can be skipped, keeps a sensible
// default, and is also in Settings; the last one sums everything up.

import { h, icon, clear } from "./dom.js";
import {
  PLAYBACK_LANGUAGES, POWER_MODES, powerModesFor, powerPayload,
  householdLanguages, playbackFromHousehold, profilePayload, recommendedModel, setupAiPlaceDefault, setupPowerDefault,
  setupProgress, setupStepAfter, setupStepBefore, setupSteps, wakeOnAccessOffered, DEVICE_REQUESTS_FEATURE,
  HOUSEHOLD_LANGUAGES_FEATURE, AI_HELPER_FEATURE,
} from "./logic.js";
import { loadPreferences, savePreferences } from "./player.js";

const STEP_KEY = "tarven.setup.step";

/**
 * @param {object} deps api, app (state, navigate, toast), editors (addStorage, editProfile) and
 *                      deviceList (makes the list of devices waiting to be let in)
 */
export function createSetupAssistant({ api, app, editors, deviceList }) {
  const { state } = app;
  const has = (feature) => state.server?.capabilities?.includes(feature);

  function remembered() {
    try { return sessionStorage.getItem(STEP_KEY); } catch { return null; }
  }

  function remember(id) {
    try { if (id) sessionStorage.setItem(STEP_KEY, id); else sessionStorage.removeItem(STEP_KEY); } catch { /* Only this tab forgets. */ }
  }

  async function load() {
    // A step whose settings can't be read starts from its defaults; none blocks the others.
    const quiet = async (read) => { try { return await read(); } catch { return null; } };
    const [power, updates, profiles, libraries, provider, translation, speech, languages] = await Promise.all([
      quiet(() => api.serverPower()), quiet(() => api.serverUpdates()), quiet(() => api.profiles()), quiet(() => api.libraries()),
      quiet(() => api.metadataProvider()),
      has("subtitle-translation-v1") ? quiet(() => api.serverTranslation()) : null,
      has("server-speech-v1") ? quiet(() => api.serverSpeech()) : null,
      has(HOUSEHOLD_LANGUAGES_FEATURE) ? quiet(() => api.householdLanguages()) : null,
    ]);
    return { power, updates, profiles: profiles?.profiles ?? [], libraries: libraries ?? [], provider, translation, speech, languages,
      features: state.server?.capabilities ?? [] };
  }

  /** The assistant at its current step; the steps re-render in place. */
  async function screen() {
    const data = await load();
    const steps = setupSteps({ power: data.power, updates: data.updates, features: state.server?.capabilities });
    const page = h("div", { class: "setup-assistant page-enter" });
    let current = steps.some((step) => step.id === remembered()) ? remembered() : steps[0].id;
    const go = async (id, reload = false) => {
      current = id;
      remember(id === "done" ? "done" : id);
      if (reload) Object.assign(data, await load());
      draw();
      page.querySelector("h1")?.focus();
    };
    const draw = () => {
      clear(page);
      const step = steps.find((candidate) => candidate.id === current);
      const view = STEPS[current]({ api, app, editors, data, deviceList, refresh: () => go(current, true) });
      const next = setupStepAfter(steps, current);
      const back = setupStepBefore(steps, current);
      const advance = async () => {
        if (view.save) await view.save();
        if (next) return go(next, true);
      };
      const message = h("p", { class: "error-text", role: "alert" });
      const primary = h("button", { type: "button", class: "primary-button large" }, next ? view.primary ?? "Continue" : "Scan and Open Home");
      primary.addEventListener("click", async () => {
        primary.disabled = true;
        message.textContent = "";
        try {
          if (next) await advance();
          else await finish(data);
        } catch (error) {
          message.textContent = error?.message ?? "That didn’t work. Try again.";
        } finally {
          primary.disabled = false;
        }
      });
      page.append(
        h("nav", { class: "setup-steps", "aria-label": "Setup steps" },
          h("ol", {}, steps.map((candidate, index) => h("li", {
            class: candidate.id === current ? "current" : index < steps.findIndex((item) => item.id === current) ? "done" : "",
            "aria-current": candidate.id === current ? "step" : null,
          }, icon(candidate.symbol, { size: 16 }), h("span", {}, candidate.title))))),
        h("section", { class: "setup-step" },
          h("p", { class: "setup-progress muted small" }, setupProgress(steps, current)),
          h("h1", { tabindex: "-1" }, view.title ?? step.title),
          view.intro ? h("p", { class: "setup-intro muted" }, view.intro) : null,
          view.body,
          message,
          h("div", { class: "setup-actions" },
            back ? h("button", { type: "button", class: "secondary-button large", onclick: () => go(back) }, "Back") : h("span"),
            h("div", { class: "button-row" },
              next && view.skippable !== false ? h("button", { type: "button", class: "link-button", onclick: () => go(next, true) }, "Skip") : null,
              primary))));
    };
    draw();
    return page;
  }

  async function finish(data) {
    remember(null);
    if (data.libraries.length) await api.scanAllLibraries();
    app.navigate({ name: "home" });
    if (data.libraries.length) app.toast("Scanning your media. Titles appear as they are found.");
  }

  return { screen };
}

// MARK: Steps

const choiceRow = (name, value, checked, title, text, extra) => h("label", { class: `setup-choice ${checked ? "selected" : ""}` },
  h("input", { type: "radio", name, value, checked }),
  h("span", { class: "setup-choice-text" }, h("strong", {}, title), text ? h("span", { class: "muted small" }, text) : null, extra ?? null));

const select = (options, value, label) => {
  const element = h("select", { class: "text-field", "aria-label": label },
    options.map(([code, name]) => h("option", { value: code, selected: code === value }, name)));
  return element;
};

const field = (label, control, note) => h("label", { class: "setup-field" }, h("span", {}, label), control,
  note ? h("span", { class: "muted small" }, note) : null);

const STEPS = {
  people({ api, data, editors, refresh }) {
    // A name and whether it is a child is all a new person needs here; the full editor has the rest.
    const name = h("input", { class: "text-field", maxlength: "64", placeholder: "Name", "aria-label": "Name of the new person" });
    const child = select([["", "Not a child"], ["6", "Child, up to FSK 6"], ["12", "Child, up to FSK 12"], ["16", "Child, up to FSK 16"]], "", "Children's profile");
    const message = h("p", { class: "error-text small", role: "alert" });
    const add = h("button", { type: "submit", class: "secondary-button" }, icon("plus", { size: 16 }), "Add");
    const form = h("form", { class: "setup-add-person" }, name, child, add);
    form.addEventListener("submit", async (event) => {
      event.preventDefault();
      add.disabled = true;
      message.textContent = "";
      try {
        const body = profilePayload(null, { role: "user", isEnabled: true, pinProtectionEnabled: false, username: name.value, accessMode: "entireLibrary" });
        const created = await api.createProfile(body);
        const id = created?.user?.id ?? created?.id;
        if (child.value && id) {
          const current = await api.profileAgeLimit(id);
          await api.setProfileAgeLimit(id, { ageLimit: Number(child.value), allowedTitleIds: [], hiddenTitleIds: [], revision: current?.revision ?? 0 });
        }
        refresh();
      } catch (error) {
        message.textContent = error?.message ?? "The profile couldn’t be added.";
        add.disabled = false;
      }
    });
    const more = h("button", { type: "button", class: "link-button" }, "More Options…");
    more.addEventListener("click", () => {
      editors.editProfile();
      document.querySelector("dialog[open]")?.addEventListener("close", () => refresh(), { once: true });
    });
    return {
      intro: "Everyone who watches gets a profile with their own progress, favorites and suggestions. A child's profile shows only titles for their age.",
      body: h("div", { class: "setup-body" },
        h("ul", { class: "setup-list" }, data.profiles.map((profile) => h("li", {},
          icon("people", { size: 16 }), h("span", {}, profile.name ?? profile.displayName ?? profile.username),
          h("span", { class: "muted small" }, profile.role === "owner" ? "Owner" : profile.ageLimit != null ? `Child, up to FSK ${profile.ageLimit}` : "")))),
        form, message,
        h("p", { class: "muted small" }, "Just you? Then continue. ", more, " sets a PIN, bedtime or titles a profile may see.")),
    };
  },

  media({ data, editors, refresh }) {
    const add = h("button", { type: "button", class: data.libraries.length ? "secondary-button" : "primary-button" }, icon("folder", { size: 16 }), "Add a Folder…");
    add.addEventListener("click", () => {
      editors.addStorage();
      document.querySelector("dialog[open]")?.addEventListener("close", () => refresh(), { once: true });
    });
    return {
      intro: "Choose the folders on the server that hold your films and shows. Tarven only reads them; it never changes, moves or deletes a file.",
      body: h("div", { class: "setup-body" },
        data.libraries.length
          ? h("ul", { class: "setup-list" }, data.libraries.map((library) => h("li", {}, icon("folder", { size: 16 }), h("span", {}, library.name),
            h("span", { class: "muted small mono" }, library.path ?? library.rootPath ?? ""))))
          : h("p", { class: "muted" }, "No folders yet."),
        h("div", { class: "button-row" }, add),
        h("p", { class: "muted small" }, "If Tarven says it may not read a folder, the message says what lets it read there.")),
    };
  },

  power({ api, data }) {
    const parts = [];
    const saves = [];
    const power = data.power;
    if (power?.available) {
      let mode = setupPowerDefault(power);
      const modes = powerModesFor(power);
      const list = h("div", { class: "setup-choices", role: "radiogroup", "aria-label": "When nobody watches" });
      const wake = h("input", { type: "checkbox", class: "switch", checked: power.wakeOnAccess !== false, "aria-label": "Wake When a Device Connects" });
      const wakeRow = h("label", { class: "setup-toggle" }, wake, h("span", {}, h("strong", {}, "Wake When a Device Connects"),
        h("span", { class: "muted small" }, "A browser or app that opens Tarven wakes the computer by itself (Wake on Access).")));
      const drawModes = () => {
        clear(list);
        for (const choice of modes) {
          const row = choiceRow("power-mode", choice.id, choice.id === mode, choice.label, choice.explanation,
            choice.id === "sleep" && String(power.wakeSupport ?? "").includes("g") ? h("span", { class: "setup-badge" }, "Recommended") : null);
          row.querySelector("input").addEventListener("change", () => { mode = choice.id; drawModes(); });
          list.append(row);
        }
        wakeRow.hidden = !wakeOnAccessOffered(power, mode);
      };
      drawModes();
      parts.push(h("h2", {}, "When Nobody Watches"), list, wakeRow);
      saves.push(async () => {
        const draft = { ...power, mode, idleMinutes: power.idleMinutes ?? 15, awakeHours: Boolean(power.awakeFrom && power.awakeUntil),
          awakeFrom: power.awakeFrom, awakeUntil: power.awakeUntil, wakeOnAccess: wake.checked };
        await api.saveServerPower(powerPayload(draft, power));
      });
    }
    const updates = data.updates;
    if (updates?.available) {
      const beta = h("input", { type: "checkbox", class: "switch", checked: updates.channel === "beta", "aria-label": "Beta Versions" });
      parts.push(h("h2", {}, "Updates"),
        h("p", { class: "muted small" }, "The server looks for a new version once a day. Installing always waits for you: Settings › Server Updates."),
        h("label", { class: "setup-toggle" }, beta, h("span", {}, h("strong", {}, "Beta Versions"),
          h("span", { class: "muted small" }, "Also install test versions before they become stable. Newer, sometimes rough."))));
      if (updates.channel) saves.push(async () => {
        const wanted = beta.checked ? "beta" : "stable";
        if (wanted !== updates.channel) await api.setUpdateChannel(wanted);
      });
    }
    return {
      intro: "How much power the server uses when nobody watches, and how it gets new versions.",
      body: h("div", { class: "setup-body" }, parts),
      save: async () => { for (const save of saves) await save(); },
    };
  },

  languages({ api, data }) {
    const saved = data.languages;
    const browser = loadPreferences();
    const audio = select([["original", "Original Sound"], ...PLAYBACK_LANGUAGES], saved?.audio ?? (browser.defaultAudioLanguage ?? "original"), "Audio");
    const subtitles = select([["off", "Off"], ...PLAYBACK_LANGUAGES], saved?.subtitles ?? (browser.defaultSubtitleLanguage ?? "off"), "Subtitles");
    const provider = data.provider;
    const token = h("input", { class: "text-field", type: "password", autocomplete: "off", spellcheck: "false",
      placeholder: provider?.hasToken ? "Saved; type to replace" : "Optional", "aria-label": "TMDB token" });
    return {
      intro: "The sound and subtitles every app starts with. Each app and person can change them later.",
      body: h("div", { class: "setup-body" },
        h("div", { class: "setup-grid" },
          field("Audio", audio, "Original Sound plays each title as it was made."),
          field("Subtitles", subtitles)),
        h("h2", {}, "Posters and Descriptions"),
        h("p", { class: "muted small" }, "A free token from The Movie Database (TMDB) gives your titles posters, descriptions and cast. Get one at themoviedb.org › Settings › API (the “API Read Access Token”). Optional."),
        field("TMDB Token", token)),
      save: async () => {
        const chosen = householdLanguages(audio.value, subtitles.value);
        if (data.languages) await api.saveHouseholdLanguages(chosen);
        savePreferences(playbackFromHousehold(loadPreferences(), chosen));
        if (provider && token.value.trim())
          await api.saveMetadataProvider({ enabled: true, language: provider.language ?? "en-US", token: token.value.trim() });
      },
    };
  },

  ai({ api, data }) {
    const translation = data.translation;
    const speech = data.speech;
    const hardware = translation?.hardware ?? speech?.hardware;
    let place = setupAiPlaceDefault(translation, speech);
    // A Mac or Linux PC can help only a server that hands out the work ("ai-helper-v1").
    const helperOffered = data.features.includes(AI_HELPER_FEATURE);
    const list = h("div", { class: "setup-choices", role: "radiogroup", "aria-label": "Where AI subtitles run" });
    const modelName = (settings) => settings?.models?.find((model) => model.name === recommendedModel(settings));
    const serverText = [modelName(translation), modelName(speech)].filter(Boolean)
      .map((model) => `${model.label}: ${model.estimate ?? ""}`.trim()).join(" ");
    const choices = [
      ["server", "On This Server", `Tarven downloads the models that suit it. ${serverText}`.trim()],
      helperOffered ? ["helper", "On a Mac or Linux PC with Tarven", "Faster and more accurate. Open Tarven on that computer, connect it, and turn on Settings › AI Helper there; it picks up the work while it is on."] : null,
      ["off", "Not Now", "Turn it on later in Settings › AI Subtitles."],
    ].filter(Boolean);
    const draw = () => {
      clear(list);
      for (const [id, title, text] of choices) {
        const row = choiceRow("ai-place", id, id === place, title, text,
          id === setupAiPlaceDefault(translation, speech) && id !== "off" ? h("span", { class: "setup-badge" }, "Recommended") : null);
        row.querySelector("input").addEventListener("change", () => { place = id; draw(); });
        list.append(row);
      }
    };
    draw();
    return {
      intro: "Tarven can write subtitles from what is said and translate subtitles into your language with small AI models. Nothing leaves your home.",
      body: h("div", { class: "setup-body" },
        hardware ? h("p", { class: "setup-hardware" }, icon("tv", { size: 16 }), hardware.summary) : null,
        translation?.advice ?? speech?.advice ? h("p", { class: "setup-advice" }, icon("info", { size: 16 }), translation?.advice ?? speech?.advice) : null,
        list,
        h("p", { class: "muted small" }, "The models come from Hugging Face (Qwen by Alibaba Cloud, Apache 2.0; Whisper by OpenAI, MIT) and stay in the server's data folder, where you can see their size and remove them.")),
      save: async () => {
        if (place === "server") {
          const translationModel = recommendedModel(translation);
          const speechModel = recommendedModel(speech);
          if (translationModel && !translation.model) await api.downloadTranslationModel(translationModel);
          if (speechModel && !speech.model) await api.downloadSpeechModel(speechModel);
        }
        if (data.features.includes(AI_HELPER_FEATURE) && place !== "off") await api.saveAiPlace(place);
      },
    };
  },

  done({ data, deviceList }) {
    const summary = [
      ["People", data.profiles.map((profile) => profile.name ?? profile.username).join(", ") || "Only you"],
      ["Media", data.libraries.length ? data.libraries.map((library) => library.name).join(", ") : "No folders yet: Settings › Storage Locations"],
      data.power?.available ? ["Power", (POWER_MODES.find((mode) => mode.id === data.power.mode) ?? {}).label ?? "Keep Running"] : null,
      data.updates?.available ? ["Updates", data.updates.channel === "beta" ? "Stable and beta versions" : "Stable versions"] : null,
      data.languages ? ["Languages", [data.languages.audio ? languageName(data.languages.audio) : "Original sound",
        data.languages.subtitles && data.languages.subtitles !== "off" ? `${languageName(data.languages.subtitles)} subtitles` : "no subtitles"].join(", ")] : null,
      data.provider ? ["Posters", data.provider.hasToken ? "From TMDB" : "Without TMDB: titles show their file names"] : null,
    ].filter(Boolean);
    return {
      title: "Tarven Is Ready",
      intro: "Everything here can be changed later in Settings.",
      skippable: false,
      body: h("div", { class: "setup-body" },
        h("dl", { class: "setup-summary" }, summary.flatMap(([term, text]) => [h("dt", {}, term), h("dd", {}, text)])),
        h("h2", {}, "Connect Your Apps"),
        h("p", { class: "muted" }, "Open Tarven on your Mac, Linux PC, iPhone, iPad or Apple TV. It finds this server by itself; when it asks to connect, allow it here or in another Tarven app."),
        data.features.includes(DEVICE_REQUESTS_FEATURE) ? deviceList?.() : null),
    };
  },
};

function languageName(code) {
  return PLAYBACK_LANGUAGES.find(([id]) => id === code)?.[1] ?? code;
}
