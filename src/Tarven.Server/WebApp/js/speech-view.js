// Settings › Server › Speech Recognition and Translation for the owner: Tarven's own engine
// (whisper.cpp or llama.cpp beside the server) with a model downloaded once or removed, the
// owner's own model file, or the owner's own service in the home network; and running jobs.

import { h, clear } from "./dom.js";
import { confirmSheet } from "./sheet.js";
import { keepsPolling, speechJobText, translationJobText, serviceRequest } from "./logic.js";

function bytes(value) {
  if (!(value > 0)) return "0 MB";
  return value >= 1e9 ? `${(value / 1e9).toFixed(1)} GB` : `${Math.round(value / 1e6)} MB`;
}

const KINDS = {
  speech: {
    title: "Speech Recognition",
    symbol: "captions",
    description: "The server writes subtitles from what is said and moves existing subtitles onto the speech, with whisper.cpp. Sound stays in memory; only the finished subtitles are kept.",
    engine: "whisper.cpp",
    missing: "whisper.cpp isn’t beside this server. Servers from now on bring their own; an older one can use your own speech service below.",
    choice: "large-v3-turbo-q5_0",
    ownHint: "The address of a whisper.cpp model file (ggml-….bin), such as one from Hugging Face.",
    serviceHint: "An OpenAI-compatible speech service such as faster-whisper-server or a whisper.cpp server, at an address in your home network. It gets the sound in memory, never the file.",
    modelPlaceholder: "whisper-1",
    running: ["waiting", "listening", "saving"],
    jobTitle: (job) => `${job.kind === "sync" ? "Syncing" : "Listening to"} ${job.title}`,
    jobText: speechJobText,
    load: (api) => api.serverSpeech(),
    background: (api) => api.background(() => api.serverSpeech()),
    download: (api, name, address) => api.downloadSpeechModel(name, address),
    remove: (api) => api.removeSpeechModel(),
    save: (api, body) => api.saveSpeechService(body),
    cancel: (api, id) => api.cancelSpeech(id),
    removeText: "Subtitles from speech stay off until a model is downloaded again. Subtitles already written stay.",
  },
  translation: {
    title: "Translation",
    symbol: "captions",
    description: "The server translates subtitles into another language with a small Qwen model and llama.cpp, the same on every system. Text stays in memory; only the finished subtitles are kept, as “Translated”.",
    engine: "llama.cpp",
    missing: "llama.cpp isn’t beside this server. Servers from now on bring their own; until then you can use your own service below.",
    choice: "qwen3.5-2b",
    ownHint: "The address of a GGUF model file for llama.cpp, such as another Qwen from Hugging Face.",
    serviceHint: "An OpenAI-compatible service such as Ollama, LM Studio or llama.cpp’s server, at an address in your home network, for example http://192.168.1.20:11434 with the model qwen3.5:2b.",
    modelPlaceholder: "qwen3.5:2b",
    running: ["waiting", "translating", "saving"],
    jobTitle: (job) => `Translating ${job.title}`,
    jobText: translationJobText,
    load: (api) => api.serverTranslation(),
    background: (api) => api.background(() => api.serverTranslation()),
    download: (api, name, address) => api.downloadTranslationModel(name, address),
    remove: (api) => api.removeTranslationModel(),
    save: (api, body) => api.saveTranslationService(body),
    cancel: (api, id) => api.cancelTranslation(id),
    removeText: "Translation stays off until a model is downloaded again. Subtitles already translated stay.",
  },
};

export function serverSpeechSection({ api, section }) {
  return engineSection({ api, section, kind: KINDS.speech, ownModels: true });
}

export function serverTranslationSection({ api, section }) {
  return engineSection({ api, section, kind: KINDS.translation, ownModels: true });
}

function engineSection({ api, section, kind, ownModels }) {
  const body = h("div", { class: "settings-rows" }, h("p", { class: "muted small" }, "Loading…"));
  const message = h("p", { class: "muted small", role: "status", "aria-live": "polite" });
  const element = section(kind.title, kind.symbol, kind.description, body, message);
  let choice = kind.choice;
  // While the owner types, a poll must not rebuild the form under their hands.
  let editing = false;
  const act = async (action) => {
    try { render(await action()); message.textContent = ""; editing = false; }
    catch (error) { message.textContent = error.message; }
  };

  function serviceForm(settings) {
    const service = settings.service ?? { mode: "builtIn", address: null, model: null, hasKey: false };
    const useService = h("input", { type: "checkbox", checked: service.mode === "service" });
    const address = h("input", { class: "input", type: "url", placeholder: "http://192.168.1.20:11434", value: service.address ?? "", "aria-label": "Service Address" });
    const model = h("input", { class: "input", type: "text", placeholder: kind.modelPlaceholder, value: service.model ?? "", "aria-label": "Model Name" });
    const key = h("input", { class: "input", type: "password", autocomplete: "off", placeholder: service.hasKey ? "Saved; type to replace" : "Optional", "aria-label": "Key" });
    for (const input of [useService, address, model, key]) input.addEventListener("input", () => { editing = true; });
    const save = h("button", { type: "button", class: "secondary-button", onclick: () => act(() => kind.save(api, serviceRequest({
      useService: useService.checked, address: address.value, model: model.value, apiKey: key.value })))
    }, "Save Service");
    const forget = service.hasKey ? h("button", { type: "button", class: "secondary-button", onclick: () => act(() => kind.save(api, serviceRequest({
      useService: useService.checked, address: address.value, model: model.value, removeKey: true })))
    }, "Forget Key") : null;
    // Always shown, as a titled group (owner, 30.11.2026: nothing hides behind a disclosure).
    return h("div", { class: "settings-group" },
      h("h3", { class: "settings-subheading" }, "Use Your Own Service"),
      h("p", { class: "muted small" }, kind.serviceHint),
      h("label", { class: "inline-control" }, useService, h("span", {}, "Use this service instead of Tarven’s model")),
      h("div", { class: "editor-path-row" }, h("label", { class: "field" }, h("span", {}, "Address"), address), h("label", { class: "field" }, h("span", {}, "Model"), model)),
      h("div", { class: "editor-path-row" }, h("label", { class: "field" }, h("span", {}, "Key"), key)),
      h("p", { class: "muted small" }, "Only addresses in your home network are used: this computer, another one at home, or one reached through Tailscale. The key stays on the server."),
      h("div", { class: "button-row" }, save, forget));
  }

  function ownModelForm() {
    const address = h("input", { class: "input", type: "url", placeholder: "https://huggingface.co/…", "aria-label": "Model File Address" });
    address.addEventListener("input", () => { editing = true; });
    return h("div", { class: "settings-group" },
      h("h3", { class: "settings-subheading" }, "Use Your Own Model File"),
      h("p", { class: "muted small" }, `${kind.ownHint} Tarven checks only that it is a model file; it replaces the model above.`),
      h("div", { class: "editor-path-row" }, h("label", { class: "field" }, h("span", {}, "Address"), address),
        h("button", { type: "button", class: "secondary-button", onclick: () => act(() => kind.download(api, "own", address.value.trim())) }, "Download Model File")));
  }

  function render(settings) {
    clear(body);
    const service = settings.service?.mode === "service";
    // What the server runs on, and a hint when a PC would do it better ("server-hardware-v1").
    if (settings.hardware) body.append(h("p", { class: "muted small" }, settings.hardware.summary));
    if (settings.advice && !service) body.append(h("p", { class: "setup-advice small" }, settings.advice));
    if (service) {
      body.append(h("p", {}, `Using your own service at ${settings.service.address}${settings.service.model ? ` · ${settings.service.model}` : ""}.`));
    } else if (!settings.available) {
      body.append(h("p", { class: "muted small" }, kind.missing));
    } else if (settings.downloading) {
      const download = settings.downloading;
      body.append(h("progress", { class: "segments-progress", max: String(Math.max(1, download.totalBytes)), value: String(download.receivedBytes) }),
        h("p", { class: "muted small" }, `Downloading the ${download.name === "own" ? "model file" : `${download.name} model`}… ${bytes(download.receivedBytes)}${download.totalBytes ? ` of ${bytes(download.totalBytes)}` : ""}`),
        h("button", { type: "button", class: "secondary-button", title: "Stops the download and removes what was downloaded.", onclick: () => act(() => kind.remove(api)) }, "Stop Download"));
    } else if (settings.model) {
      const label = settings.model === "own" ? "Your own model file" : settings.models.find((entry) => entry.name === settings.model)?.label ?? settings.model;
      body.append(h("p", {}, `Model: ${label} · ${bytes(settings.modelBytes)}`),
        h("button", { type: "button", class: "secondary-button danger", title: "Deletes the model from the server’s data folder.",
          onclick: () => confirmSheet({ symbol: "trash", title: `Remove the ${kind.title} Model?`, confirm: "Remove Model", message: kind.removeText })
            .then((done) => { if (done) act(() => kind.remove(api)); }) }, "Remove Model…"));
    } else {
      const options = h("div", { class: "settings-choice-list", role: "radiogroup", "aria-label": "Model" });
      const recommended = settings.models.find((entry) => entry.fit === "recommended")?.name;
      if (recommended && !editing) choice = recommended;
      if (!settings.models.some((entry) => entry.name === choice)) choice = settings.models[0]?.name;
      for (const entry of settings.models) {
        const radio = h("input", { type: "radio", name: `${kind.title}-model`, value: entry.name, checked: entry.name === choice });
        radio.addEventListener("change", () => { choice = entry.name; editing = true; });
        options.append(h("label", { class: "inline-control" }, radio, h("span", {},
          entry.fit === "recommended" ? h("strong", {}, "Recommended here · ") : null,
          `${entry.label} · ${entry.description}`,
          entry.estimate ? h("span", { class: entry.fit === "tooBig" ? "error-text small" : "muted small" }, ` ${entry.estimate}`) : null)));
      }
      body.append(options, h("button", { type: "button", class: "primary-button", title: "Downloads the chosen model once into the server’s data folder.",
        onclick: () => act(() => kind.download(api, choice)) }, "Download Model"));
    }
    if (settings.downloadError) body.append(h("p", { class: "error-text small" }, settings.downloadError));
    if (!service && settings.available && ownModels && !settings.downloading) body.append(ownModelForm());
    if (settings.service) body.append(serviceForm(settings));
    for (const job of (settings.jobs ?? []).filter((entry) => kind.running.includes(entry.state))) {
      body.append(h("div", { class: "settings-card small" },
        h("div", { class: "settings-card-main" }, h("div", { class: "settings-card-title" }, kind.jobTitle(job)),
          h("div", { class: "muted small" }, kind.jobText(job))),
        h("div", { class: "settings-card-actions" }, h("button", { type: "button", class: "secondary-button", title: "Stops it; nothing is saved.",
          onclick: () => act(async () => { await kind.cancel(api, job.mediaId); return kind.load(api); }) }, "Cancel"))));
    }
    return settings;
  }
  let last = null;
  const startedAt = Date.now();
  let everConnected = false;
  const polling = () => {
    everConnected ||= element.isConnected;
    return keepsPolling({ connected: element.isConnected, everConnected, startedAt, now: Date.now() });
  };
  // A hidden tab asks nothing; the reads say they are the page's own (audit W7, S15).
  const tick = async () => {
    if (!polling()) return;
    if (globalThis.document?.hidden || editing) { setTimeout(tick, 10000); return; }
    try { last = render(await kind.background(api)); } catch (error) { message.textContent = error.message; }
    const busy = last?.downloading || (last?.jobs ?? []).some((job) => kind.running.includes(job.state));
    if (polling()) setTimeout(tick, busy ? 2000 : 10000);
  };
  tick();
  return element;
}

/**
 * Settings › Server › Where AI Runs ("ai-helper-v1"): the server itself, or a Mac or Linux PC with
 * Tarven that turned on AI Helper, which fetches the work while it is on.
 */
export function serverAiPlaceSection({ api, section }) {
  const body = h("div", { class: "settings-rows" }, h("p", { class: "muted small" }, "Loading…"));
  const message = h("p", { class: "muted small", role: "status", "aria-live": "polite" });
  const element = section("Where AI Runs", "tv", "Speech recognition and translation can run on this server or on a Mac or Linux PC with Tarven, which is often much faster. Text and sound stay in memory there too.", body, message);
  const save = async (settings, change) => {
    try {
      render(await api.saveAiPlaces({ speechPlace: settings.speechPlace, translationPlace: settings.translationPlace,
        helperDeviceId: settings.helperDeviceId ?? null, serverFallback: settings.serverFallback, ...change }));
      message.textContent = "";
    } catch (error) { message.textContent = error.message; }
  };
  const placeSelect = (label, value, onChange) => {
    const select = h("select", { class: "text-field", "aria-label": label },
      h("option", { value: "server", selected: value === "server" }, "This Server"),
      h("option", { value: "helper", selected: value === "helper" }, "A Mac or Linux PC"));
    select.addEventListener("change", () => onChange(select.value));
    return h("label", { class: "settings-row" }, h("span", {}, label), select);
  };
  function render(settings) {
    clear(body);
    body.append(
      placeSelect("Speech Recognition", settings.speechPlace, (value) => save(settings, { speechPlace: value })),
      placeSelect("Translation", settings.translationPlace, (value) => save(settings, { translationPlace: value })));
    const helpers = settings.helpers ?? [];
    if (!helpers.length) {
      body.append(h("p", { class: "muted small" }, "No Mac or Linux PC has offered to help yet. In Tarven on that computer, open Settings › AI Helper and turn it on."));
    } else {
      const device = h("select", { class: "text-field", "aria-label": "Which computer" },
        h("option", { value: "", selected: !settings.helperDeviceId }, "Any That Is On"),
        helpers.map((helper) => h("option", { value: helper.deviceId, selected: helper.deviceId === settings.helperDeviceId }, helper.name)));
      device.addEventListener("change", () => save(settings, { helperDeviceId: device.value || null }));
      body.append(h("label", { class: "settings-row" }, h("span", {}, "Computer"), device));
      for (const helper of helpers) body.append(h("p", { class: "muted small" },
        `${helper.name}: ${helper.online ? "on" : "away"}${helper.acceleration === "metal" ? " · graphics chip" : ""} · `
        + `${helper.translationModels.length ? "translates" : "no translation model"} · ${helper.speechModels.length ? "listens" : "no speech model"}`));
    }
    const fallback = h("input", { type: "checkbox", class: "switch", checked: Boolean(settings.serverFallback), "aria-label": "Server takes over" });
    fallback.addEventListener("change", () => save(settings, { serverFallback: fallback.checked }));
    body.append(h("label", { class: "settings-row" }, h("span", {}, "If the computer is away for a day, the server does it"), fallback));
  }
  api.aiPlaces().then(render).catch((error) => { message.textContent = error.message; });
  return element;
}
