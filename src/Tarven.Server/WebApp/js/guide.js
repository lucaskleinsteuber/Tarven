// The tour (owner feedback 30.11.2026): short pages with a picture each about what Tarven does,
// offered once after the first sign-in in this browser and any time from Settings › About. Each
// page can open the real settings it talks about.

import { h, icon } from "./dom.js";

/**
 * The tour's pages for this profile. `owner` adds the server's page; `downloads` the page about
 * watching without the server (not in a browser, which can't keep downloads).
 */
export function guidePages({ owner = false, downloads = false } = {}) {
  return [
    { symbol: "home", title: "Home and Continue Watching",
      text: "Home shows what you were watching, what is new and what Tarven suggests. Continue Watching picks up where you stopped, on every device.",
      settings: { label: "Open Settings › Home", page: "home" } },
    { symbol: "library", title: "Library, Collections and Wishes",
      text: "Browse movies and shows, filter and sort them. Collections keep series of films together, and Wishes let everyone ask for what is missing.",
      settings: null },
    { symbol: "play", title: "Playing",
      text: "Skip Intro jumps past openings. Subtitles and sound are in the player's menu, Night Sound keeps voices clear at night, and after two episodes nobody touched Tarven asks “Still watching?”.",
      settings: { label: "Open Settings › Playback", page: "playback" } },
    { symbol: "people", title: "Profiles, PINs and Screen Time",
      text: "Everyone gets a profile with their own progress, favorites and watchlist. A PIN keeps a profile private, and children's profiles can have a bedtime and a daily limit.",
      settings: { label: "Open Settings › Profile", page: "profile" } },
    ...(downloads ? [{ symbol: "arrowDown", title: "Downloads",
      text: "Download a title to watch it without the server, on a train or a plane. Downloads stay on this device until you remove them.",
      settings: { label: "Open Settings › Downloads", page: "downloads" } }] : []),
    { symbol: "gear", title: "Settings",
      text: "Every page in Settings says what it is for, and Search finds any setting by its name.",
      settings: { label: "Open Settings", page: "general" } },
    ...(owner ? [{ symbol: "tv", title: "Your Server",
      text: "As the owner you choose the Storage Locations Tarven reads, how it writes subtitles and finds intros, its Backups, and when it sleeps to save power.",
      settings: { label: "Open Settings › Storage Locations", page: "library" } }] : []),
  ];
}

/**
 * Shows the tour as a sheet: one page at a time with Back and Next, Escape or Skip Tour to end.
 * `openSettings(page)` leaves the tour for that settings page.
 */
export function openGuide({ owner = false, openSettings }) {
  const pages = guidePages({ owner });
  let index = 0;
  const picture = h("div", { class: "guide-picture", "aria-hidden": "true" });
  const title = h("h2", { id: "guide-title" });
  const text = h("p", { class: "guide-text" });
  const counter = h("span", { class: "muted small", "aria-live": "polite" });
  const settingsButton = h("button", { type: "button", class: "link-button" });
  const back = h("button", { type: "button", class: "secondary-button" }, "Back");
  const next = h("button", { type: "button", class: "primary-button" }, "Next");
  const skip = h("button", { type: "button", class: "link-button" }, "Skip Tour");
  const dots = h("div", { class: "guide-dots", "aria-hidden": "true" }, pages.map(() => h("span")));
  const dialog = h("dialog", { class: "sheet guide-sheet", "aria-labelledby": "guide-title" },
    picture, title, text, settingsButton, dots,
    h("div", { class: "guide-actions" }, skip, counter, h("span", { class: "spacer" }), back, next));
  const close = () => { if (dialog.open) dialog.close(); dialog.remove(); };
  const show = () => {
    const page = pages[index];
    picture.replaceChildren(icon(page.symbol, { size: 54 }));
    title.textContent = page.title;
    text.textContent = page.text;
    settingsButton.hidden = !page.settings;
    settingsButton.textContent = page.settings?.label ?? "";
    counter.textContent = `${index + 1} of ${pages.length}`;
    back.disabled = index === 0;
    next.textContent = index === pages.length - 1 ? "Start Watching" : "Next";
    [...dots.children].forEach((dot, at) => dot.classList.toggle("current", at === index));
    next.focus();
  };
  back.addEventListener("click", () => { if (index > 0) { index -= 1; show(); } });
  next.addEventListener("click", () => { if (index < pages.length - 1) { index += 1; show(); } else close(); });
  skip.addEventListener("click", close);
  settingsButton.addEventListener("click", () => { const page = pages[index].settings?.page; close(); if (page) openSettings?.(page); });
  dialog.addEventListener("keydown", (event) => {
    if (event.key === "ArrowRight" && index < pages.length - 1) { index += 1; show(); }
    if (event.key === "ArrowLeft" && index > 0) { index -= 1; show(); }
  });
  dialog.addEventListener("cancel", (event) => { event.preventDefault(); close(); });
  globalThis.addEventListener?.("tarven:page", close, { once: true });
  document.body.append(dialog);
  dialog.showModal?.();
  show();
  return { close, pages };
}
