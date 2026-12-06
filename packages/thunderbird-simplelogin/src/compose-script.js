"use strict";

// Heartbeat: Thunderbird fires nothing when a custom From is typed (onIdentityChanged only covers the
// dropdown).
(() => {
  const FALLBACK_INTERVAL_MS = 900;
  let timer = null;

  const tick = () => browser.runtime.sendMessage({ type: "sl:tick" }).catch(() => {
    // Stop once the add-on is gone rather than log every tick.
    if (!browser.runtime?.id) stop();
  });

  function stop() {
    if (timer !== null) clearInterval(timer);
    timer = null;
  }

  async function readInterval() {
    try {
      const { pollIntervalMs } = await browser.storage.local.get("pollIntervalMs");
      if (Number.isFinite(pollIntervalMs) && pollIntervalMs >= 250) return pollIntervalMs;
    } catch {
      /* fallback is fine */
    }
    return FALLBACK_INTERVAL_MS;
  }

  async function start() {
    stop();
    const interval = await readInterval();
    tick();
    timer = setInterval(tick, interval);
  }

  browser.storage.onChanged.addListener((changes, area) => {
    if (area === "local" && "pollIntervalMs" in changes) start();
  });

  window.addEventListener("unload", stop, { once: true });
  start();
})();
