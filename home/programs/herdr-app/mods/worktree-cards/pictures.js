// A repo's logo: its origin's owner picture, as the profile-pictures mod shows
// it. Mods can't import each other's files, so remote.js is a copy of that
// mod's (model.test.mjs checks they match), and this follows its main.js.

import { exec, appHome } from "herdr";
import { parseRemote, realHost, pictureFor } from "./remote.js";

// Hidden, so writing a picture doesn't hot-reload the mod.
const CACHE = "mods/worktree-cards/.cache";
const downloads = {}; // picture path -> its download (an owner's repos share one)

// The picture's path under the Herdr folder, or null (no remote, no network).
export async function logo(cwd, on) {
  try {
    const r = await exec("git", ["remote", "get-url", "origin"], { cwd, on });
    const remote = r.code === 0 ? parseRemote(r.stdout) : null;
    if (!remote) return null;
    // An ssh remote can name a Host alias from ~/.ssh/config (a work account's key).
    if (!/^https?:/i.test(r.stdout.trim())) {
      const ssh = await exec("ssh", ["-G", remote.host], { on }).catch(() => null);
      remote.host = realHost(remote.host, ssh?.stdout);
    }
    const pic = await pictureFor(remote, true, exec);
    if (!pic) return null;
    const file = `${CACHE}/${pic.id.replace(/[^\w.-]+/g, "_")}.png`;
    return (await (downloads[file] ??= download(pic.sources, `${appHome()}/${file}`))) ? file : null;
  } catch {
    return null;
  }
}

// The first source that gives an image (a private server's login page is HTML). A gh source
// keeps the token inside gh; sh writes its bytes, as exec's output is text.
async function download(sources, out) {
  for (const s of sources) {
    // URLs come from API answers: only web addresses reach curl, and gh only https.
    if (!(s.gh ? /^https:\/\//i : /^https?:\/\//i).test(s.url)) continue;
    const r = s.gh
      ? await exec("sh", ["-c", 'mkdir -p "$(dirname "$2")" && gh api "$1" > "$2" && file -b --mime-type "$2"', "sh", s.url, out])
      : await exec("curl", ["-fsSL", "--max-time", "15", "--create-dirs", "-o", out, "-w", "%{content_type}", s.url]);
    if (r.code === 0 && r.stdout.startsWith("image/")) return true;
  }
  return false;
}
