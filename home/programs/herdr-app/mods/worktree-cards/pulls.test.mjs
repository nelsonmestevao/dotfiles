// node --test mods/worktree-cards/pulls.test.mjs
import assert from "node:assert/strict";
import test from "node:test";
import { parsePulls, pullOf, waitsFor } from "./pulls.js";

const pr = (more = {}) => ({ number: 7, headRefName: "ne/one", isCrossRepository: false, isDraft: false, reviewDecision: "", mergeStateStatus: "CLEAN", statusCheckRollup: [{ conclusion: "SUCCESS" }], ...more });

test("gh's answer: two lists, without the forks' own", () => {
  assert.deepEqual(parsePulls(`${JSON.stringify([pr(), pr({ isCrossRepository: true })])}\n[]\n`), { open: [pr()], merged: [] });
  assert.equal(parsePulls(""), null);
  assert.equal(parsePulls("[]\n"), null);
  assert.equal(parsePulls("no git remotes found"), null);
});

test("what a pull request waits for", () => {
  const says = (more) => { const { text, tone } = waitsFor(pr(more)); return [text, tone]; };
  assert.deepEqual(says({}), ["ready to merge", "good"]);
  assert.deepEqual(says({ statusCheckRollup: [] }), ["ready to merge", "good"]);
  assert.deepEqual(says({ statusCheckRollup: [{ state: "SUCCESS" }, { conclusion: "", status: "IN_PROGRESS" }] }), ["checks running", "wait"]);
  assert.deepEqual(says({ mergeStateStatus: "BEHIND", statusCheckRollup: [{ conclusion: "FAILURE" }], isDraft: true }), ["draft, checks failing", "bad"]);
  assert.deepEqual(says({ mergeStateStatus: "DIRTY" }), ["has conflicts", "bad"]);
  assert.deepEqual(says({ isDraft: true }), ["draft", null]);
  assert.deepEqual(says({ mergeStateStatus: "BLOCKED", reviewDecision: "REVIEW_REQUIRED" }), ["needs a review", null]);
  assert.deepEqual(says({ mergeStateStatus: "UNKNOWN" }), ["open", null]);
});

test("a merged one shows only for the commits it had", () => {
  const tree = { branch: "ne/one", head: "aaa", main: false };
  const merged = pr({ headRefOid: "bbb" });
  assert.equal(pullOf(tree, { open: [], merged: [merged] }, {}), null);
  assert.equal(pullOf(tree, { open: [], merged: [merged] }, { "aaa 7": true }).merged, true);
  assert.equal(pullOf({ ...tree, head: "bbb" }, { open: [], merged: [merged] }, {}).text, "merged");
  // The branch has a new one.
  assert.equal(pullOf({ ...tree, head: "bbb" }, { open: [pr({ number: 8 })], merged: [merged] }, {}).number, 8);
  assert.equal(pullOf({ ...tree, main: true }, { open: [pr()], merged: [] }, {}), null);
  assert.equal(pullOf(tree, null, {}), null);
});
