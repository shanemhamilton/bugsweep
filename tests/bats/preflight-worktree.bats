#!/usr/bin/env bats
#
# Tests for scripts/preflight.sh --worktree — the concurrency-safe entry point that
# lets N subagents (one metaswarm orchestrator dispatching up to 5 in parallel) each
# get their own linked worktree + collision-free branch, cut from the SAME repo,
# without ever touching the user's working tree/branch or each other's worktrees.
#
# bugsweep-p74: see scripts/preflight.sh header for the full design rationale.

PREFLIGHT_SH="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)/scripts/preflight.sh"
RECON_PLAN_SH="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)/scripts/recon-plan.sh"
FINALIZE_SH="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)/scripts/finalize.sh"
CLOSEOUT_SH="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)/scripts/closeout.sh"
STATE_SH="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)/scripts/state.sh"
SKILL_MD="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)/SKILL.md"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

_make_git_repo() {
  local dir="$1"
  git init -q "$dir"
  git -C "$dir" config user.email "test@bugsweep"
  git -C "$dir" config user.name  "bugsweep-test"
  # Explicit non-protected branch name: bugsweep refuses to start from a dirty
  # protected branch (main/master/develop/...) in the DEFAULT (non-worktree)
  # mode, which is a deliberate, separate safety rule (see preflight.sh's
  # protected-branch guard) — not something these worktree/concurrency tests
  # are exercising. Using "dev" here mirrors bugsweep's own documented usage
  # (run from a feature/dev branch) and keeps this file's dirty-tree tests
  # independent of the local git config's init.defaultBranch.
  git -C "$dir" checkout -q -b dev
  printf 'base\n' > "${dir}/app.txt"
  git -C "$dir" add app.txt
  git -C "$dir" commit -m "init" -q
}

# Content hash of the user's tracked+untracked working-tree files (excluding
# .git and bugsweep's own .bugsweep/ bookkeeping dir), used to prove the user's
# ACTUAL working tree is byte-identical before/after a worktree-mode preflight.
# .bugsweep/ is deliberately excluded: it is bugsweep's own internal state
# (run dirs, cross-run state, leases, linked worktrees) — its existence/growth
# is the intended, documented side effect of running preflight at all (and it
# is already git-ignored via preflight's info/exclude entry, so `git status
# --porcelain` never sees it). What must NOT change is everything the user
# actually authored.
_tree_hash() {
  local dir="$1"
  ( cd "$dir" && \
    find . -path ./.git -prune -o -path ./.bugsweep -prune -o -type f -print0 2>/dev/null \
      | sort -z \
      | xargs -0 shasum 2>/dev/null \
      | shasum | awk '{print $1}' )
}

setup() {
  START_CWD="$(pwd)"
  BATS_TMP="$(cd "$(mktemp -d)" && pwd -P)"
  REPO="${BATS_TMP}/repo"
  _make_git_repo "$REPO"
  ORIG_BRANCH="$(git -C "$REPO" symbolic-ref --short HEAD)"
  cd "$REPO"
}

teardown() {
  cd "$START_CWD"
  # Best-effort: prune any leftover linked worktrees before removing the repo dir.
  git -C "$REPO" worktree prune >/dev/null 2>&1 || true
  rm -rf "$BATS_TMP"
}

# ---------------------------------------------------------------------------
# Single-invocation behavior
# ---------------------------------------------------------------------------

@test "preflight --worktree: emits WORKTREE, BRANCH, and PREFLIGHT_OK" {
  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -eq 0 ]
  echo "$output" | grep -qE '^WORKTREE='
  echo "$output" | grep -qE '^BRANCH=bugsweep/'
  echo "$output" | grep -q "PREFLIGHT_OK"

  local run_dir branch run_id
  run_dir="$(echo "$output" | sed -n 's/^RUN_DIR=//p')"
  branch="$(echo "$output" | sed -n 's/^BRANCH=//p')"
  run_id="$(sed -n "s/^BUGSWEEP_RUN_ID='\([^']*\)'$/\1/p" "${run_dir}/state.env")"
  [ -n "$run_id" ]
  [ "$run_id" = "${run_dir##*/run-}" ]
  [ "$branch" = "bugsweep/${run_id}" ]
}

@test "preflight --worktree: persists mode and freezes exact path scope" {
  mkdir -p "${REPO}/src"
  printf 'inside\n' > "${REPO}/src/in.txt"
  printf 'outside\n' > "${REPO}/outside.txt"
  git -C "$REPO" add src/in.txt outside.txt
  git -C "$REPO" commit -q -m 'add scope fixtures'

  run bash "$PREFLIGHT_SH" --mode fix --scope src --worktree

  [ "$status" -eq 0 ]
  local run_dir
  run_dir="$(echo "$output" | sed -n 's/^RUN_DIR=//p')"
  grep -q "BUGSWEEP_MODE='fix'" "${run_dir}/state.env"
  grep -q "BUGSWEEP_SCOPE='src'" "${run_dir}/state.env"
  grep -qx 'src/in.txt' "${run_dir}/scope-files.txt"
  ! grep -q 'outside.txt' "${run_dir}/scope-files.txt"
}

@test "preflight --worktree: resolves repository-relative scope from a nested caller" {
  mkdir -p "${REPO}/src" "${REPO}/nested"
  printf 'inside\n' > "${REPO}/src/in.txt"
  git -C "$REPO" add src/in.txt
  git -C "$REPO" commit -q -m 'add nested scope fixture'

  cd "${REPO}/nested"
  run bash "$PREFLIGHT_SH" --scope src --worktree

  [ "$status" -eq 0 ]
  local run_dir
  run_dir="$(echo "$output" | sed -n 's/^RUN_DIR=//p')"
  grep -qx 'src/in.txt' "${run_dir}/scope-files.txt"
}

@test "preflight --worktree: recon plans the exact non-ASCII path and its size" {
  local scope="café.py" run_dir
  git -C "$REPO" config core.precomposeUnicode true
  git -C "$REPO" config core.quotePath true
  printf 'pass\n' > "${REPO}/${scope}"
  git -C "$REPO" add -- "$scope"
  git -C "$REPO" commit -q -m 'add non-ASCII scope fixture'

  run bash "$PREFLIGHT_SH" --worktree --mode detect --scope "$scope"
  [ "$status" -eq 0 ]
  run_dir="$(echo "$output" | sed -n 's/^RUN_DIR=//p')"
  run bash "$RECON_PLAN_SH" "$run_dir" < "${run_dir}/scope-files.txt"
  [ "$status" -eq 0 ]
  python3 - "${run_dir}/recon-plan.json" "$scope" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    plan = json.load(handle)
batch, = plan["batches"]
assert batch["files"] == [sys.argv[2]], batch
assert batch["size_status"] == "known", batch
assert batch["byte_count"] == 5, batch
assert plan["missing_size_files"] == [], plan
PY
  printf '%s\n' "$scope" | cmp - "${run_dir}/scope-files.txt"
}

@test "preflight --worktree: rejects control characters in scoped filenames before branch creation" {
  local path=$'two\nlines.py'
  printf 'pass\n' > "${REPO}/${path}"
  git -C "$REPO" add -- "$path"
  git -C "$REPO" commit -q -m 'add multiline scope fixture'

  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -ne 0 ]
  [[ "$output" == *"control characters in tracked path"* ]]
  [ -z "$(git -C "$REPO" branch --list 'bugsweep/*')" ]
}

@test "preflight --worktree: rejects an empty path scope before branch creation" {
  run bash "$PREFLIGHT_SH" --mode fix --scope missing --worktree

  [ "$status" -ne 0 ]
  echo "$output" | grep -q 'scope contains no tracked files'
  [ -z "$(git -C "$REPO" branch --list 'bugsweep/*')" ]
}

@test "preflight --worktree: refuses to create another branch while closeout is blocked" {
  mkdir -p "${REPO}/.bugsweep/state/closeout-blocked"
  printf '{"outcome":"INCOMPLETE_CLEANUP"}\n' > "${REPO}/.bugsweep/state/closeout-blocked/run-old.json"

  run bash "$PREFLIGHT_SH" --worktree

  [ "$status" -ne 0 ]
  echo "$output" | grep -qi "prior Bugsweep closeout is incomplete"
  [ -z "$(git -C "$REPO" branch --list 'bugsweep/*')" ]
  [ -z "$(git -C "$REPO" worktree list --porcelain | grep "${REPO}/.bugsweep/worktrees/" || true)" ]
}

@test "preflight --worktree: ordinary retry cannot accumulate a branch inside the lease grace window" {
  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -eq 0 ]
  local first_branch
  first_branch="$(echo "$output" | sed -n 's/^BRANCH=//p')"

  run bash "$PREFLIGHT_SH" --worktree

  [ "$status" -ne 0 ]
  echo "$output" | grep -qi "unresolved branch"
  [ "$(git -C "$REPO" branch --list 'bugsweep/*' | wc -l | tr -d ' ')" -eq 1 ]
  git -C "$REPO" branch --list 'bugsweep/*' | grep -qF "$first_branch"
}

@test "preflight --worktree --concurrent explicitly permits a sibling live run" {
  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -eq 0 ]

  run bash "$PREFLIGHT_SH" --worktree --concurrent

  [ "$status" -eq 0 ]
  [ "$(git -C "$REPO" branch --list 'bugsweep/*' | wc -l | tr -d ' ')" -eq 2 ]
}

@test "preflight --worktree: does not touch the user's current branch" {
  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -eq 0 ]
  [ "$(git -C "$REPO" symbolic-ref --short HEAD)" = "$ORIG_BRANCH" ]
}

@test "preflight --worktree: does not stash and reports STASH=none" {
  printf 'dirty\n' >> "${REPO}/app.txt"

  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -eq 0 ]
  echo "$output" | grep -q "STASH=none"
  # The user's dirty file must remain dirty (untouched), not stashed away.
  grep -q "dirty" "${REPO}/app.txt"
  git -C "$REPO" stash list | grep -qv . || true
  [ -z "$(git -C "$REPO" stash list)" ]
}

@test "preflight --worktree: the created worktree is checked out on the new branch and is a distinct directory" {
  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -eq 0 ]

  local wt branch
  wt="$(echo "$output" | sed -n 's/^WORKTREE=//p')"
  branch="$(echo "$output" | sed -n 's/^BRANCH=//p')"

  [ -d "$wt" ]
  [ "$wt" != "$REPO" ]
  [ "$(git -C "$wt" symbolic-ref --short HEAD)" = "$branch" ]
}

@test "preflight --worktree: worktree is anchored under the MAIN repo root, not a nested worktree path" {
  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -eq 0 ]
  local wt main_repo_physical
  wt="$(echo "$output" | sed -n 's/^WORKTREE=//p')"
  main_repo_physical="$(cd "$REPO" && pwd -P)"
  case "$wt" in
    "${main_repo_physical}"/.bugsweep/worktrees/*) : ;;
    *) echo "worktree not under main repo root: $wt"; false ;;
  esac
}

@test "preflight --worktree: symlinked checkout records physical paths through recorded closeout" {
  local alias="${BATS_TMP}/repo-alias"
  ln -s "$REPO" "$alias"
  cd "$alias"

  run env BUGSWEEP_TARGET_ROOT="$alias" bash "$PREFLIGHT_SH" --worktree
  [ "$status" -eq 0 ]
  local run_dir wt branch tip bundle bundle_sha
  run_dir="$(echo "$output" | sed -n 's/^RUN_DIR=//p')"
  wt="$(echo "$output" | sed -n 's/^WORKTREE=//p')"
  branch="$(echo "$output" | sed -n 's/^BRANCH=//p')"
  [ "$run_dir" = "$(cd "$run_dir" && pwd -P)" ]
  [ "$wt" = "$(cd "$wt" && pwd -P)" ]
  grep -q "BUGSWEEP_RUN_DIR='${run_dir}'" "${run_dir}/state.env"
  grep -q "BUGSWEEP_WORKTREE='${wt}'" "${run_dir}/state.env"

  cd "$wt"
  run bash "$FINALIZE_SH" "$run_dir"
  [ "$status" -eq 0 ]
  # This deliberately unfinished audit has follow-up work. Its tracker
  # obligation must remain enforced even when the checkout was entered
  # through an alias.
  python3 -c 'import json, sys; assert json.load(open(sys.argv[1]))["follow_up"]' \
    "${run_dir}/run-summary.json"
  run bash "$CLOSEOUT_SH" "$run_dir" recorded
  [ "$status" -ne 0 ]
  echo "$output" | grep -q "verified tracker readback missing keys: run:${branch#bugsweep/}:follow-up"

  bundle="${run_dir}/recovery.bundle"
  git -C "$REPO" bundle create "$bundle" "refs/heads/${branch}" >/dev/null
  tip="$(git -C "$REPO" rev-parse "$branch")"
  bundle_sha="$(shasum -a 256 "$bundle" | awk '{print $1}')"
  printf '{"provider":"beads","item_id":"RUN-CLOSEOUT","finding_key":"RUN-CLOSEOUT","readback_verified":true,"recovery_bundle":"%s","recovery_sha256":"%s"}\n' \
    "$bundle" "$bundle_sha" > "${run_dir}/tracker-receipts.jsonl"
  printf '{"provider":"beads","item_id":"RUN-FOLLOW-UP","finding_key":"run:%s:follow-up","readback_verified":true}\n' \
    "${branch#bugsweep/}" >> "${run_dir}/tracker-receipts.jsonl"
  printf '{"approved":true,"branch":"%s","tip":"%s","bundle_sha256":"%s"}\n' \
    "$branch" "$tip" "$bundle_sha" > "${run_dir}/deletion-review.json"

  run bash "$CLOSEOUT_SH" "$run_dir" recorded
  [ "$status" -eq 0 ]
  [ ! -d "$wt" ]
  [ -z "$(git -C "$REPO" branch --list "$branch")" ]
}

@test "preflight --worktree: refuses when a rebase is in progress" {
  mkdir -p "${REPO}/.git/rebase-merge"
  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -ne 0 ]
  echo "$output" | grep -qi "rebase"
}

@test "preflight --worktree: refuses on detached HEAD" {
  git -C "$REPO" checkout -q --detach
  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -ne 0 ]
  echo "$output" | grep -qi "detached"
}

@test "preflight --worktree: refuses when repo has no commits" {
  local empty="${BATS_TMP}/empty-repo"
  git init -q "$empty"
  git -C "$empty" config user.email "test@bugsweep"
  git -C "$empty" config user.name "bugsweep-test"
  cd "$empty"
  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -ne 0 ]
  echo "$output" | grep -qi "no commits"
}

@test "default (non --worktree) preflight still stashes and checks out in the shared tree" {
  printf 'dirty\n' >> "${REPO}/app.txt"
  run bash "$PREFLIGHT_SH"
  [ "$status" -eq 0 ]
  echo "$output" | grep -qE '^BRANCH=bugsweep/'
  echo "$output" | grep -qv '^WORKTREE='
  # dirty work should have been stashed, not left in the tree
  ! grep -q "dirty" "${REPO}/app.txt"
  [ -n "$(git -C "$REPO" stash list)" ]
  # current branch changed to the new bugsweep branch (legacy in-place behavior)
  case "$(git -C "$REPO" symbolic-ref --short HEAD)" in bugsweep/*) : ;; *) false ;; esac
}

# ---------------------------------------------------------------------------
# Concurrency: 5 parallel --worktree invocations (acceptance criterion #1, #4)
# ---------------------------------------------------------------------------

@test "5 concurrent preflight --worktree runs yield 5 distinct worktrees/branches and leave the user's tree untouched" {
  local before_hash before_branch
  before_branch="$(git -C "$REPO" symbolic-ref --short HEAD)"
  before_hash="$(_tree_hash "$REPO")"
  local before_status
  before_status="$(git -C "$REPO" status --porcelain)"

  local outdir="${BATS_TMP}/outs"
  mkdir -p "$outdir"

  local pids=""
  for i in 1 2 3 4 5; do
    ( cd "$REPO" && bash "$PREFLIGHT_SH" --worktree --concurrent > "${outdir}/out.${i}" 2>"${outdir}/err.${i}" ) &
    pids="$pids $!"
  done
  local rc=0
  for p in $pids; do
    wait "$p" || rc=1
  done
  [ "$rc" -eq 0 ]

  # Collect WORKTREE= and BRANCH= from each output; every one must be distinct.
  local worktrees="" branches=""
  for i in 1 2 3 4 5; do
    cat "${outdir}/out.${i}" >&2  # surfaced on failure via bats output capture
    grep -q "PREFLIGHT_OK" "${outdir}/out.${i}"
    local wt br
    wt="$(sed -n 's/^WORKTREE=//p' "${outdir}/out.${i}")"
    br="$(sed -n 's/^BRANCH=//p' "${outdir}/out.${i}")"
    [ -n "$wt" ]
    [ -n "$br" ]
    worktrees="${worktrees}${wt}"$'\n'
    branches="${branches}${br}"$'\n'
  done

  local uniq_wt uniq_br
  uniq_wt="$(printf '%s' "$worktrees" | sed '/^$/d' | sort -u | wc -l | tr -d ' ')"
  uniq_br="$(printf '%s' "$branches" | sed '/^$/d' | sort -u | wc -l | tr -d ' ')"
  [ "$uniq_wt" -eq 5 ]
  [ "$uniq_br" -eq 5 ]

  # The user's tree/branch must be exactly as it was.
  [ "$(git -C "$REPO" symbolic-ref --short HEAD)" = "$before_branch" ]
  [ "$(_tree_hash "$REPO")" = "$before_hash" ]
  [ "$(git -C "$REPO" status --porcelain)" = "$before_status" ]
}

# ---------------------------------------------------------------------------
# Review BLOCKER B: lease must survive preflight's own exit
# ---------------------------------------------------------------------------

@test "worktree lease survives preflight's own exit (grace window prevents premature reclaim)" {
  # Plain subprocess, NO BUGSWEEP_LEASE_PID override: this is the REAL invocation
  # path. preflight exits immediately after printing PREFLIGHT_OK, so any
  # liveness scheme keyed to a pid that dies with preflight must NOT cause the
  # lease to be reclaimed while the run is still in-flight — a dead pid alone is
  # normal; reclaim additionally requires the lease file to age past the grace
  # window (BUGSWEEP_LEASE_GRACE_SECONDS, default 900s).
  bash "$PREFLIGHT_SH" --worktree > "${BATS_TMP}/pf.out" 2>/dev/null
  local run_dir
  run_dir="$(sed -n 's/^RUN_DIR=//p' "${BATS_TMP}/pf.out")"
  [ -n "$run_dir" ]

  run bash "$STATE_SH" lease-list
  [ "$status" -eq 0 ]
  echo "$output" | grep -qF "$run_dir"
}

# ---------------------------------------------------------------------------
# Review BLOCKER C: exclude entry must anchor to the COMMON git dir
# ---------------------------------------------------------------------------

@test "default preflight run inside a linked worktree keeps .bugsweep/ excluded in the MAIN checkout" {
  local main_repo="${BATS_TMP}/main-repo"
  _make_git_repo "$main_repo"
  git -C "$main_repo" worktree add -q -b user-feature "${BATS_TMP}/user-wt"
  cd "${BATS_TMP}/user-wt"

  run bash "$PREFLIGHT_SH"
  [ "$status" -eq 0 ]
  echo "$output" | grep -q "PREFLIGHT_OK"

  # The run dir lands under the MAIN repo root (BUGSWEEP_REPO_ROOT anchors to
  # the common git dir). Unless the exclude entry is written to the COMMON git
  # dir's info/exclude — the only exclude file git actually reads — .bugsweep/
  # shows up untracked in the main checkout, one `git add -A` away from being
  # committed into real history.
  run git -C "$main_repo" status --porcelain
  ! echo "$output" | grep -q "\.bugsweep"
  grep -qx '.bugsweep/' "${main_repo}/.git/info/exclude"
}

# ---------------------------------------------------------------------------
# Review MAJOR E: finalize must understand worktree mode
# ---------------------------------------------------------------------------

@test "finalize in worktree mode: no branch-return warning, handoff records worktree_path" {
  run bash "$PREFLIGHT_SH" --worktree
  [ "$status" -eq 0 ]
  local run_dir wt
  run_dir="$(echo "$output" | sed -n 's/^RUN_DIR=//p')"
  wt="$(echo "$output" | sed -n 's/^WORKTREE=//p')"
  [ -n "$run_dir" ]
  [ -n "$wt" ]

  printf 'fix\n' > "${wt}/fix.txt"
  cd "$wt"
  # Finalize writes artifacts and a closeout blocker; it does not reap or
  # broad-stage the worktree before tracker disposition.
  run bash "$FINALIZE_SH" "$run_dir"
  [ "$status" -eq 0 ]

  # No misleading generic warning from git's (correct) refusal to check out a
  # branch that is held by the user's main checkout; instead an accurate,
  # worktree-aware line.
  ! echo "$output" | grep -q "could not switch back"
  echo "$output" | grep -qi "worktree run"

  # The user's checkout is untouched.
  [ "$(git -C "$REPO" symbolic-ref --short HEAD)" = "$ORIG_BRANCH" ]
  [ -d "$wt" ]

  # Both owned resources remain explicitly pending closeout.
  git -C "$REPO" branch --list 'bugsweep/*' | grep -q .
  find "${REPO}/.bugsweep/state/closeout-blocked" -name '*.json' | grep -q .

  # Handoff carries the manual-cleanup breadcrumb.
  python3 - "${run_dir}/post-finalize-handoff.json" "$wt" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d.get("worktree_path") == sys.argv[2], repr(d.get("worktree_path"))
PY
}

# ---------------------------------------------------------------------------
# Review MINOR F: SKILL.md must document the worktree contract
# ---------------------------------------------------------------------------

@test "SKILL.md documents the --worktree preflight contract" {
  grep -q -- '--worktree' "$SKILL_MD"
  grep -q 'BUGSWEEP_LEASE_PID' "$SKILL_MD"
  grep -q '\.bugsweep/worktrees' "$SKILL_MD"
  grep -qi 'Use `preflight.sh --worktree`' "$SKILL_MD"
  grep -qi 'worktree identity' "$SKILL_MD"
  grep -qi 'Only an orchestrator intentionally starting a genuinely independent sibling audit adds `--concurrent`' "$SKILL_MD"
}

# ---------------------------------------------------------------------------
# bugsweep-8d0 dataloss review, BLOCKER A: preflight must acquire this run's
# lease BEFORE `git worktree add` creates the worktree, so a lease-less
# bugsweep worktree can never legitimately exist (closing the TOCTOU window
# a concurrent sibling's --reap-worktrees call could otherwise land in).
# ---------------------------------------------------------------------------

@test "preflight --worktree: the lease exists and the worktree directory does not, at the exact instant before 'git worktree add' runs (BLOCKER A ordering)" {
  # _PREFLIGHT_TEST_PRE_ADD_HOOK is a test-only hook (see preflight.sh) that
  # is eval'd inside preflight's own process, in the worktree-mode branch,
  # immediately after the lease is acquired and immediately before `git
  # worktree add` executes. It shares preflight's variable scope, so it can
  # assert on $worktree_path directly. A nonzero exit here surfaces as
  # preflight's own exit status.
  run env _PREFLIGHT_TEST_PRE_ADD_HOOK='
    lease_count=$(find .bugsweep/state/leases -type f -name "*.json" 2>/dev/null | wc -l | tr -d " ")
    [ "$lease_count" = "1" ] || exit 90
    [ ! -e "$worktree_path" ] || exit 91
  ' bash "$PREFLIGHT_SH" --worktree

  [ "$status" -eq 0 ]
  echo "$output" | grep -q "PREFLIGHT_OK"
}

@test "preflight --worktree: releases the pre-acquired lease and cleans up the run dir if 'git worktree add' fails (BLOCKER A ordering)" {
  # Force `git worktree add` to fail deterministically (no write permission
  # on its parent dir) without needing to race a concurrent process. This
  # exercises the NEW failure-path cleanup: a lease acquired before the add
  # attempt must not be left behind as an orphan when the add itself fails.
  mkdir -p "${REPO}/.bugsweep/worktrees"
  chmod 555 "${REPO}/.bugsweep/worktrees"

  run bash "$PREFLIGHT_SH" --worktree
  local rc="$status"

  chmod 755 "${REPO}/.bugsweep/worktrees"  # restore so teardown can clean up

  [ "$rc" -ne 0 ]
  echo "$output" | grep -qi "could not create worktree"
  [ -z "$(find "${REPO}/.bugsweep/state/leases" -type f -name '*.json' 2>/dev/null)" ]
}

# ---------------------------------------------------------------------------
# The broad reaper remains documented only as manual crash recovery. Normal
# preflight/finalize must use exact per-run closeout instead.
# ---------------------------------------------------------------------------

@test "SKILL.md keeps normal runs out of repository-wide reaping" {
  grep -qi 'Normal runs never invoke a repository-wide reaper' "$SKILL_MD"
  grep -qi 'Crash recovery' "$SKILL_MD"
  grep -qi 'manual' "$SKILL_MD"
  grep -q -- '--reap-worktrees' "$SKILL_MD"
}

# ---------------------------------------------------------------------------
# trippro-utxbg: atomic scope freeze + setup-incomplete fail-closed checks
# ---------------------------------------------------------------------------

@test "preflight --worktree freezes scope-files.txt atomically before state.env and clears .preflight-incomplete on success" {
  run env _PREFLIGHT_TEST_PRE_STATE_HOOK='
    [ -s "${run_dir}/scope-files.txt" ] || exit 92
    [ -s "${run_dir}/source-files.nul" ] || exit 93
    [ -f "${run_dir}/.preflight-incomplete" ] || exit 94
    [ ! -e "${run_dir}/state.env" ] || exit 95
    [ ! -e "$worktree_path" ] || exit 96
  ' bash "$PREFLIGHT_SH" --worktree

  [ "$status" -eq 0 ]
  local run_dir
  run_dir="$(echo "$output" | sed -n 's/^RUN_DIR=//p')"
  [ -s "${run_dir}/scope-files.txt" ]
  [ ! -e "${run_dir}/.preflight-incomplete" ]
}

@test "preflight --worktree SIGKILL at worktree or post-setup boundaries leaves setup-incomplete recovery that never claims complete" {
  local run_status_sh
  run_status_sh="$(dirname "$PREFLIGHT_SH")/run-status.sh"

  # 1. Kill before git worktree add (state.env + scope-files.txt + .preflight-incomplete already exist)
  run env _PREFLIGHT_TEST_PRE_ADD_HOOK='kill -KILL $$' bash "$PREFLIGHT_SH" --worktree
  [ "$status" -ne 0 ]
  local killed_run_dir
  killed_run_dir="$(find "${REPO}/.bugsweep" -maxdepth 1 -type d -name 'run-*' | head -1)"
  [ -n "$killed_run_dir" ]
  [ -f "${killed_run_dir}/.preflight-incomplete" ]
  [ -s "${killed_run_dir}/scope-files.txt" ]
  [ -f "${killed_run_dir}/state.env" ]
  [ ! -e "${REPO}/.bugsweep/worktrees/${killed_run_dir##*/run-}" ]

  run bash "$run_status_sh" "$killed_run_dir" --json
  [ "$status" -eq 2 ]
  echo "$output" | grep -q '"status": "invalid"'
  rm -rf "$killed_run_dir" "${REPO}/.bugsweep/state"

  # 2. Kill right after git worktree add before preflight completes indexing/preparation
  run env _PREFLIGHT_TEST_POST_SETUP_HOOK='kill -KILL $$' bash "$PREFLIGHT_SH" --worktree
  [ "$status" -ne 0 ]
  killed_run_dir="$(find "${REPO}/.bugsweep" -maxdepth 1 -type d -name 'run-*' | head -1)"
  [ -n "$killed_run_dir" ]
  [ -f "${killed_run_dir}/.preflight-incomplete" ]
  [ -s "${killed_run_dir}/scope-files.txt" ]

  # Even if report.md is later placed there, finalize.sh must never report status=complete.
  printf '# Fake report\n' > "${killed_run_dir}/report.md"
  run bash "$FINALIZE_SH" "$killed_run_dir"
  [ "$status" -eq 0 ]
  python3 - "${killed_run_dir}/run-summary.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["status"] in {"stalled", "partial"}, d
PY

  run bash "$run_status_sh" "$killed_run_dir" --json
  [ "$status" -eq 2 ]
  echo "$output" | grep -q '"status": "invalid"'
}

@test "default preflight freezes scope atomically before branch checkout and interruption restores branch/stash without claiming complete" {
  local run_status_sh
  run_status_sh="$(dirname "$PREFLIGHT_SH")/run-status.sh"

  # Kill before git checkout -b: no orphan bugsweep/* branch exists yet, while scope+state+marker already exist.
  run env _PREFLIGHT_TEST_PRE_BRANCH_HOOK='
    [ -s "${run_dir}/scope-files.txt" ] || exit 92
    [ -f "${run_dir}/state.env" ] || exit 93
    [ -f "${run_dir}/.preflight-incomplete" ] || exit 94
    ! git -C "$target_root" show-ref --verify --quiet "refs/heads/${branch}" || exit 95
    kill -KILL $$
  ' bash "$PREFLIGHT_SH"
  [ "$status" -ne 0 ]
  [ -z "$(git -C "$REPO" branch --list 'bugsweep/*')" ]
  local aborted_run
  aborted_run="$(find "${REPO}/.bugsweep" -maxdepth 1 -type d -name 'run-*' | head -1)"
  [ -s "${aborted_run}/scope-files.txt" ]
  [ -f "${aborted_run}/.preflight-incomplete" ]
  rm -rf "$aborted_run" "${REPO}/.bugsweep/state"

  # Kill after branch creation: finalize restores dev + stash and never marks complete; run-status returns invalid.
  printf 'dirty change\n' >> "${REPO}/app.txt"
  run env _PREFLIGHT_TEST_POST_SETUP_HOOK='kill -KILL $$' bash "$PREFLIGHT_SH"
  [ "$status" -ne 0 ]
  aborted_run="$(find "${REPO}/.bugsweep" -maxdepth 1 -type d -name 'run-*' | head -1)"
  [ -s "${aborted_run}/scope-files.txt" ]
  [ -f "${aborted_run}/.preflight-incomplete" ]

  run bash "$FINALIZE_SH" "$aborted_run"
  [ "$status" -eq 0 ]
  [ "$(git -C "$REPO" symbolic-ref --short HEAD)" = "$ORIG_BRANCH" ]
  grep -q 'dirty change' "${REPO}/app.txt"
  python3 - "${aborted_run}/run-summary.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["status"] in {"stalled", "partial"}, d
PY
  run bash "$run_status_sh" "$aborted_run" --json
  [ "$status" -eq 2 ]
  echo "$output" | grep -q '"status": "invalid"'
}

@test "default preflight rejects a newly staged-only --scope before stashing user work or creating run dir" {
  mkdir -p "${REPO}/staged_only"
  printf 'staged content\n' > "${REPO}/staged_only/new.py"
  git -C "$REPO" add staged_only/new.py
  printf 'uncommitted edit\n' >> "${REPO}/app.txt"

  run bash "$PREFLIGHT_SH" --scope staged_only
  [ "$status" -ne 0 ]
  echo "$output" | grep -q 'scope contains no tracked files: staged_only'
  [ -z "$(git -C "$REPO" stash list)" ]
  [ -z "$(find "${REPO}/.bugsweep" -maxdepth 1 -type d -name 'run-*' 2>/dev/null)" ]
  [ "$(git -C "$REPO" symbolic-ref --short HEAD)" = "$ORIG_BRANCH" ]
  grep -q 'uncommitted edit' "${REPO}/app.txt"
  git -C "$REPO" diff --cached --name-only | grep -qx 'staged_only/new.py'
}
