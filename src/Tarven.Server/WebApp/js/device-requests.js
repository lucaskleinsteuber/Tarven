// Devices waiting to be let in ("device-requests-v1"): a new app asks to connect, and the owner
// allows it here after comparing the code the device shows, without typing it. A banner on every
// page while the owner is signed in, and a list for the setup assistant's last step.

import { h, icon, clear } from "./dom.js";
import { DEVICE_REQUESTS_FEATURE, formatCode, managementPermissions, pairingDigits } from "./logic.js";

const POLL_MS = 6_000;

export function createDeviceRequests({ api, app }) {
  const { state } = app;
  let timer = null;
  let banner = null;
  const lists = new Set();
  const handled = new Set();

  const offered = () => state.server?.capabilities?.includes(DEVICE_REQUESTS_FEATURE) && managementPermissions(state.profile).owner;

  async function tick() {
    if (!offered()) return show([]);
    if (document.hidden) return;
    try { show((await api.pendingDevices()) ?? []); }
    catch { /* A locked or offline server lists nothing until the next try. */ }
  }

  function show(requests) {
    const waiting = requests.filter((request) => !handled.has(request.id));
    for (const list of [...lists]) {
      if (!list.isConnected) { lists.delete(list); continue; }
      fill(list, waiting);
    }
    // The setup assistant's list shows them already; the banner waits until it is gone.
    if (!waiting.length || lists.size) { banner?.remove(); banner = null; return; }
    if (!banner) {
      banner = h("aside", { class: "device-request-banner", role: "status", "aria-live": "polite" });
      document.body.append(banner);
    }
    clear(banner);
    banner.append(card(waiting[0], waiting.length - 1));
  }

  function fill(list, waiting) {
    clear(list);
    if (!waiting.length) {
      list.append(h("p", { class: "muted small" }, "No device is asking right now. A new app asks as soon as you choose this server in it."));
      return;
    }
    for (const request of waiting) list.append(card(request, 0));
  }

  function card(request, more) {
    const message = h("p", { class: "error-text small", role: "alert" });
    const typed = request.code ? null : h("input", { class: "text-field", inputmode: "numeric", maxlength: "9", placeholder: "0000 0000",
      "aria-label": `Code ${request.deviceName} shows` });
    typed?.addEventListener("input", () => { typed.value = formatCode(pairingDigits(typed.value)); });
    const decide = async (approve, button) => {
      button.disabled = true;
      message.textContent = "";
      try {
        // After a restart the server no longer knows the code: the owner types it to compare.
        if (approve && typed) {
          const found = await api.lookupDevicePairing(pairingDigits(typed.value));
          if (found?.id !== request.id) throw new Error("That is not the code this device shows.");
        }
        await (approve ? api.approveDevicePairing(request.id) : api.denyDevicePairing(request.id));
        handled.add(request.id);
        app.toast(approve ? `${request.deviceName} can now use Tarven.` : `${request.deviceName} was turned away.`);
        void tick();
      } catch (error) {
        message.textContent = error?.message ?? "That didn’t work. Try again.";
        button.disabled = false;
      }
    };
    const allow = h("button", { type: "button", class: "primary-button" }, "Allow");
    const deny = h("button", { type: "button", class: "secondary-button" }, "Deny");
    allow.addEventListener("click", () => decide(true, allow));
    deny.addEventListener("click", () => decide(false, deny));
    return h("div", { class: "device-request" },
      icon(platformIcon(request.platform), { size: 22 }),
      h("div", { class: "device-request-text" },
        h("strong", {}, `${request.deviceName} wants to connect`),
        request.code
          ? h("span", {}, "Allow it only if it shows ", h("span", { class: "device-request-code" }, formatCode(request.code)), ".")
          : h("span", { class: "muted small" }, "Type the code it shows to compare."),
        typed, more > 0 ? h("span", { class: "muted small" }, `${more} more waiting`) : null, message),
      h("div", { class: "button-row" }, deny, allow));
  }

  return {
    start() {
      if (timer || !offered()) return;
      void tick();
      timer = setInterval(tick, POLL_MS);
    },
    stop() {
      clearInterval(timer);
      timer = null;
      banner?.remove();
      banner = null;
    },
    /** A list of the waiting devices that keeps itself current while it is on the page. */
    list() {
      const list = h("div", { class: "device-request-list" }, h("p", { class: "muted small" }, "Looking for devices…"));
      lists.add(list);
      void tick();
      return list;
    },
  };
}

function platformIcon(platform) {
  return platform === "tvos" ? "tv" : platform === "ios" ? "cards" : platform === "web" ? "home" : "tv";
}
