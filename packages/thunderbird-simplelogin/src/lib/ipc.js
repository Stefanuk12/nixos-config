"use strict";

globalThis.SLIpc = (() => {
  const ATTEMPTS = 4;
  const BACKOFF_MS = 150;

  const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

  // Always resolves; total failure is { ok: false, unreachable: true }.
  async function send(type, payload = {}) {
    let last = "no response";

    for (let attempt = 1; attempt <= ATTEMPTS; attempt++) {
      try {
        const response = await browser.runtime.sendMessage({ type, ...payload });
        // The background answers every type, so undefined means nothing was listening.
        if (response !== undefined) return response;
        last = "the background page did not respond";
      } catch (e) {
        last = e.message;
      }

      if (attempt < ATTEMPTS) await sleep(BACKOFF_MS * attempt);
    }

    return {
      ok: false,
      unreachable: true,
      error: `The add-on's background page is not responding (${last}). Restarting Thunderbird usually clears it; if it persists, check the Error Console with Ctrl+Shift+J.`,
    };
  }

  return { send };
})();
