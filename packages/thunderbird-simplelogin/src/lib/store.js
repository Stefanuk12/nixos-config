"use strict";

// One blob rather than four caches: classification needs aliases and suffixes mutually consistent.
globalThis.SLStore = (() => {
  let inflight = null;

  async function fetchSnapshot(apiKey, hostname) {
    const user = await SLApi.userInfo(apiKey);
    const [aliases, options, mailboxes] = await Promise.all([
      SLApi.listAliases(apiKey),
      SLApi.aliasOptions(apiKey, hostname),
      SLApi.listMailboxes(apiKey),
    ]);

    return {
      aliases: aliases.items,
      truncated: aliases.truncated,
      options,
      mailboxes,
      isPremium: Boolean(user.is_premium || user.in_trial),
      userEmail: user.email || "",
      maxAliasFreePlan: user.max_alias_free_plan ?? null,
      fetchedAt: Date.now(),
    };
  }

  async function getSnapshot({ force = false, hostname = null } = {}) {
    const settings = await SLPrefs.getSettings();
    if (!settings.apiKey) return { snapshot: null, error: null, settings };

    const cached = await SLPrefs.getCache();
    const fresh = cached && Date.now() - cached.fetchedAt < settings.cacheTtlMs;
    if (fresh && !force) return { snapshot: cached, error: null, settings };

    if (!inflight) {
      inflight = fetchSnapshot(settings.apiKey, hostname)
        .then(async (snapshot) => {
          await SLPrefs.setCache(snapshot);
          return snapshot;
        })
        .finally(() => {
          inflight = null;
        });
    }

    try {
      return { snapshot: await inflight, error: null, settings };
    } catch (e) {
      // A stale snapshot still classifies known aliases; don't blank the UI on a flaky network.
      return { snapshot: cached || null, error: { message: e.message, code: e.code || "error" }, settings };
    }
  }

  async function addAlias(alias) {
    const cached = await SLPrefs.getCache();
    if (!cached) return;
    const others = (cached.aliases || []).filter((a) => a.id !== alias.id);
    await SLPrefs.setCache({ ...cached, aliases: [alias, ...others] });
  }

  async function patchAlias(aliasId, patch) {
    const cached = await SLPrefs.getCache();
    if (!cached) return;
    await SLPrefs.setCache({
      ...cached,
      aliases: (cached.aliases || []).map((a) => (a.id === aliasId ? { ...a, ...patch } : a)),
    });
  }

  async function removeAlias(aliasId) {
    const cached = await SLPrefs.getCache();
    if (!cached) return;
    await SLPrefs.setCache({
      ...cached,
      aliases: (cached.aliases || []).filter((a) => a.id !== aliasId),
    });
  }

  // In memory per hostname: compose re-checks on every keystroke.
  const recommendations = new Map();

  async function recommendationFor(hostname, apiKey) {
    if (!hostname || !apiKey) return null;
    if (recommendations.has(hostname)) return recommendations.get(hostname);

    let recommendation = null;
    try {
      const options = await SLApi.aliasOptions(apiKey, hostname);
      const hit = options?.recommendation;
      if (hit?.alias && (!hit.hostname || hit.hostname === hostname)) recommendation = hit;
    } catch {
      /* not worth surfacing */
    }

    recommendations.set(hostname, recommendation);
    return recommendation;
  }

  return { getSnapshot, addAlias, patchAlias, removeAlias, recommendationFor };
})();
