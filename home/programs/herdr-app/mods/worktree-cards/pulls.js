// What GitHub says of a project's pull requests, for the cards. Apart from
// main.js so node can test it: node --test mods/worktree-cards/pulls.test.mjs

const OPEN = "number,title,url,isDraft,headRefName,isCrossRepository,reviewDecision,mergeStateStatus,statusCheckRollup";
const MERGED = "number,title,url,headRefName,headRefOid,isCrossRepository";
// One command, as a machine refuses a burst of them: the open ones on the first
// line, the merged ones on the next.
export const pullsCommand = ["sh", ["-c", `gh pr list --limit 50 --json ${OPEN} && gh pr list --state merged --limit 50 --json ${MERGED}`]];

// { open, merged }, or null when that's no answer.
export function parsePulls(out) {
  try {
    const [open, merged] = out.trim().split("\n").map((line) => JSON.parse(line).filter((pr) => !pr.isCrossRepository));
    return open && merged ? { open, merged } : null;
  } catch {
    return null;
  }
}

function checks(list) {
  const results = (list ?? []).map((c) => c.conclusion || c.state || "PENDING");
  if (results.some((r) => !["SUCCESS", "NEUTRAL", "SKIPPED", "PENDING", "EXPECTED"].includes(r))) return "failing";
  return results.some((r) => ["PENDING", "EXPECTED"].includes(r)) ? "running" : null;
}

// What an open pull request waits for: { text, tone }. GitHub's CLEAN means it
// would merge now. herd's is_ready() says the same.
export function waitsFor(pr) {
  const ci = checks(pr.statusCheckRollup);
  const [text, tone] = pr.mergeStateStatus === "DIRTY" ? ["has conflicts", "bad"]
    : ci === "failing" ? ["checks failing", "bad"]
    : pr.reviewDecision === "CHANGES_REQUESTED" ? ["changes requested", "bad"]
    : ci === "running" ? ["checks running", "wait"]
    : pr.isDraft ? ["draft", null]
    : pr.mergeStateStatus === "CLEAN" ? ["ready to merge", "good"]
    : pr.reviewDecision === "REVIEW_REQUIRED" ? ["needs a review", null]
    : pr.mergeStateStatus === "BEHIND" ? ["behind its base", null]
    : ["open", null];
  return { text: pr.isDraft && text !== "draft" ? `draft, ${text}` : text, tone };
}

// The merged pull requests a worktree may belong to. Its branch may have been
// used again since, so its commit has to be one the pull request had.
export const mergedFor = (tree, pulls) =>
  !tree.branch || pulls.open.some((pr) => pr.headRefName === tree.branch) ? [] : pulls.merged.filter((pr) => pr.headRefName === tree.branch);

// The pull request to show on a card, or null. `inside`: the merged ones known
// to have the worktree's commit, by "commit number".
export function pullOf(tree, pulls, inside) {
  if (!tree?.branch || tree.main || !pulls) return null;
  const open = pulls.open.find((pr) => pr.headRefName === tree.branch);
  if (open) return { ...open, ...waitsFor(open), merged: false };
  const merged = mergedFor(tree, pulls).find((pr) => pr.headRefOid === tree.head || inside[`${tree.head} ${pr.number}`]);
  return merged ? { ...merged, text: "merged", tone: "merged", merged: true } : null;
}
