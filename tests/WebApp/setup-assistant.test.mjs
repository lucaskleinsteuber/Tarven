import test from "node:test";
import assert from "node:assert/strict";
import {
  setupSteps, setupStepAfter, setupStepBefore, setupProgress, setupPowerDefault, playbackFromHousehold,
  householdLanguages, recommendedModel, setupAiPlaceDefault, normalizePreferences,
} from "../../src/Tarven.Server/WebApp/js/logic.js";

const ids = (steps) => steps.map((step) => step.id);

test("a Linux package server with AI gets every step", () => {
  const steps = setupSteps({ power: { available: true }, updates: { available: true }, features: ["subtitle-translation-v1", "server-speech-v1"] });
  assert.deepEqual(ids(steps), ["people", "media", "power", "languages", "ai", "done"]);
  assert.equal(setupStepAfter(steps, "media"), "power");
  assert.equal(setupStepBefore(steps, "media"), "people");
  assert.equal(setupStepBefore(steps, "people"), null);
  assert.equal(setupStepAfter(steps, "done"), null);
  assert.equal(setupProgress(steps, "languages"), "Step 4 of 6");
});

test("Docker has no power or update step, an older server no AI step", () => {
  assert.deepEqual(ids(setupSteps({ power: { available: false }, updates: { available: false }, features: [] })),
    ["people", "media", "languages", "done"]);
  // Updates alone (a Linux package without power saving) still get the step.
  assert.ok(ids(setupSteps({ power: null, updates: { available: true }, features: [] })).includes("power"));
});

test("a home server that can be woken sleeps, one that can't only stops Tarven, a desktop keeps its choice", () => {
  assert.equal(setupPowerDefault({ available: true, hosting: "linuxServer", mode: "off", wakeSupport: "pumbg" }), "sleep");
  assert.equal(setupPowerDefault({ available: true, hosting: "linuxServer", mode: "off", wakeSupport: "" }), "stop");
  assert.equal(setupPowerDefault({ available: true, hosting: "linuxServer", mode: "shutdown", wakeSupport: "g" }), "shutdown");
  assert.equal(setupPowerDefault({ available: true, hosting: "macApp", mode: "off" }), "off");
  assert.equal(setupPowerDefault({ available: false }), null);
});

test("the household's languages become this browser's when it has none", () => {
  const start = normalizePreferences(null);
  const german = playbackFromHousehold(start, { audio: "de", subtitles: "off" });
  assert.equal(german.defaultAudioLanguage, "de");
  assert.equal(german.defaultSubtitleLanguage, "off");
  const original = playbackFromHousehold(start, { audio: null, subtitles: "en" });
  assert.equal(original.defaultAudioLanguage, "original");
  assert.equal(original.defaultSubtitleLanguage, "en");
  assert.equal(playbackFromHousehold(start, { audio: "<x>", subtitles: "../" }).defaultAudioLanguage, "original");
});

test("the assistant's choices become the household's languages", () => {
  assert.deepEqual(householdLanguages("original", "off"), { audio: null, subtitles: "off" });
  assert.deepEqual(householdLanguages("fr", "de"), { audio: "fr", subtitles: "de" });
});

test("the recommended model and where AI runs come from the server's advice", () => {
  const translation = { models: [{ name: "qwen3.5-0.8b", fit: "fits" }, { name: "qwen3.5-2b", fit: "recommended" }], advice: null };
  assert.equal(recommendedModel(translation), "qwen3.5-2b");
  assert.equal(recommendedModel({ models: [] }), null);
  assert.equal(setupAiPlaceDefault(translation, null), "server");
  assert.equal(setupAiPlaceDefault({ ...translation, advice: "This server is slow." }, null), "helper");
  assert.equal(setupAiPlaceDefault({ place: "server", advice: "slow" }, null), "server");
});
