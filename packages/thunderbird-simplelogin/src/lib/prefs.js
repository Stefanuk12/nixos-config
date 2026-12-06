"use strict";

// Settings live under discrete keys so one field can be written without read-modify-write.
globalThis.SLPrefs = (() => {
  const DEFAULTS = {
    apiKey: "",

    // Empty = let SimpleLogin pick the account default.
    defaultMailboxIds: [],

    autoCreateOnSend: true,

    // "reverse-alias": recipients become reverse-aliases, sent from the real mailbox (paid plan).
    // "identity": sent directly as an alias identity; needs the outgoing server to accept it.
    // Exclusive because SimpleLogin authorises reverse-alias sends on the envelope MAIL FROM,
    // which follows the identity.
    sendMode: "reverse-alias",

    strictRewrite: true,

    expandMailingLists: true,

    aliasNote: "Created from Thunderbird",

    pollIntervalMs: 900,

    cacheTtlMs: 5 * 60 * 1000,

    autoAliasOnReply: true,

    suggestByRecipient: true,

    // Off by default: the only setting that rewrites stored mail (re-import + delete).
    restoreSentRecipients: false,
  };

  const SETTING_KEYS = Object.keys(DEFAULTS);

  const STATE_DEFAULTS = { createdIdentityIds: [] };

  // Lets the key come from a password manager via a managed-storage manifest.
  async function managedApiKey() {
    try {
      const managed = await browser.storage.managed.get("apiKey");
      return typeof managed?.apiKey === "string" ? managed.apiKey.trim() : "";
    } catch {
      return "";
    }
  }

  async function getSettings() {
    const stored = await browser.storage.local.get(SETTING_KEYS);
    const settings = { ...DEFAULTS, ...stored };

    const managed = await managedApiKey();
    settings.apiKeyIsManaged = Boolean(managed);
    if (managed) settings.apiKey = managed;

    return settings;
  }

  async function setSettings(patch) {
    const clean = {};
    for (const [k, v] of Object.entries(patch)) {
      if (SETTING_KEYS.includes(k)) clean[k] = v;
    }
    await browser.storage.local.set(clean);
    return getSettings();
  }

  async function getState() {
    const stored = await browser.storage.local.get(Object.keys(STATE_DEFAULTS));
    return { ...STATE_DEFAULTS, ...stored };
  }

  async function setState(patch) {
    await browser.storage.local.set(patch);
    return getState();
  }

  async function getCache() {
    const { cache } = await browser.storage.local.get("cache");
    return cache || null;
  }

  const setCache = (cache) => browser.storage.local.set({ cache });
  const clearCache = () => browser.storage.local.remove("cache");

  return { DEFAULTS, getSettings, setSettings, getState, setState, getCache, setCache, clearCache };
})();
