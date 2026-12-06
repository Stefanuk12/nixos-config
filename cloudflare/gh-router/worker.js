// Routes gh.petrovic.foo to the self-hosted Forgejo or github.com.
// Probe Forgejo, not GitHub: GitHub answers 401 to anonymous git-receive-pack even for public
// repos, so a GitHub-side probe would misroute every push. Unknown falls through to GitHub.

const GITHUB = "https://github.com";
const FORGEJO = "https://git.petrovic.foo";

const GIT_SUFFIX = /\/(?:info\/refs|git-upload-pack|git-receive-pack|info\/lfs\/.*)$/;
const REPO_PATH = /^\/([^/]+)\/([^/]+?)(?:\.git)?$/;

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const repo = REPO_PATH.exec(url.pathname.replace(GIT_SUFFIX, ""));

    let target = FORGEJO;
    let probe = "skipped";
    if (repo) {
      probe = await probeForgejo(repo[1], repo[2], ctx);
      target = probe === 200 || probe === 401 ? FORGEJO : GITHUB;
    }

    // 307: a 302 would downgrade git-lfs's batch POST to a GET.
    return new Response(null, {
      status: 307,
      headers: {
        location: target + url.pathname + url.search,
        "cache-control": "no-store",
        "x-router-probe": String(probe),
      },
    });
  },
};

async function probeForgejo(owner, name, ctx) {
  const probeUrl =
    `${FORGEJO}/${encodeURIComponent(owner)}/${encodeURIComponent(name)}` +
    `.git/info/refs?service=git-upload-pack`;
  const key = new Request(probeUrl, { method: "GET" });

  const hit = await caches.default.match(key);
  if (hit) return Number(hit.headers.get("x-probe-status"));

  let status;
  try {
    status = (await fetch(probeUrl, { redirect: "manual" })).status;
  } catch {
    return 0; // Forgejo unreachable: fall through to GitHub rather than 5xx.
  }

  ctx.waitUntil(
    caches.default.put(
      key,
      new Response(null, {
        headers: { "cache-control": "max-age=300", "x-probe-status": String(status) },
      }),
    ),
  );
  return status;
}
