# Changelog

All notable changes to bugsweep are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.8.1] - 2026-12-10

### Fixed

- Handle empty confirmed-ledger counts without failing under strict shell mode.
- Allow canonical relative in-repository symlinks in worktree and merged-tree
  verification while rejecting escaping, broken, cyclic, absolute, and `.git` links.
- Make preflight scope and state writes atomic, and prevent terminal commands from
  reporting completion when preflight is incomplete or the scope manifest is unsafe.
- Move hosted macOS CI and its strict native-runner evidence contract to `macos-15`.

## [0.8.0] - 2026-10-11

### Changed

- Bound context batches by configurable file and byte limits, retain deferred work,
  and complete context, hunt, review, and checkpoint for each admitted slice.
- Trace lifecycle, shared-state, transaction, and API/error contracts alongside
  security paths, while retaining the same source, review, and executable-proof gates.
- Build local priority evidence in detect-only mode even when baseline execution is
  unavailable; missing checks remain unknown.

### Fixed

- Keep exact audit membership separate from the 200-file display summary so larger
  histories do not make previously audited paths look new.
- Bind extraction to the audited checkout with run-local indexes, and invalidate
  reachability conclusions when directed edges or entry seeds change.
- Accept baseline receipts at the integration baseline gate and preserve immutable
  evidence across integration retries without relaxing verification or source checks.
- Preserve the saved run counter on Linux when using the no-Python state fallback.
- Read proxy secret permissions portably while still requiring a regular file with
  mode `0600` before any Docker access.
- Record canonical run/worktree paths and resolve the Git executable so filesystem
  aliases on macOS satisfy the same strict identity checks used on Linux.
- Bind landed closeout to its run ID and load trusted proof modules independently
  of the audited checkout, preserving the integration receipt's proof fields.
- Support preflight's sibling worktree and evidence layout during integration,
  rejecting tracked paths that could overwrite evidence before Git changes trees.

### Evaluation

- Add optional context on/off and cold/warm measurement with explicit provenance and
  accounting. Runtime oracles and live paired runs are still required before claiming
  improved detection, precision, or cost.

## [0.7.1] - 2026-09-26

Hardened review-gate alignment, prompt injection defenses, and lifecycle test suite
reconciliation. Low and medium severity findings now consistently require K native
reviewer votes before landing, branch cleanup strictly validates ownership, prompt
evaluators treat repository content as untrusted, and the Bats integration test suite
is reconciled with the v0.7.0 single-worktree lifecycle contract.

### Security

- **Review gate parity & prompt injection hardening:** Closed review-gate drift where low and
  medium fixes were documented to need 1 review but required K=3 votes at closeout. Aligned docs,
  scripts, and Repro eligibility checks to require K native votes uniformly.
- **Ledger vote verification:** Fixed ledger vote checking to avoid keying on model-written
  fix severity, preventing bypasses via severity downgrade.
- **Branch protection in cleanup:** `bugsweep-cleanup.sh` now strictly validates branch ownership
  and refuses non-`bugsweep/*` branches before merging or deleting.
- **Prompt injection hardening:** Hardened Hunt, Challenge, and Referee prompts to treat target
  comments, docs, and repository instruction files as untrusted claims, preventing embedded
  comments from misleading Skeptics into rejecting legitimate findings.

### Fixed

- **Bats test suite lifecycle reconciliation:** Reconciled Bats contract and integration test suite
  with the v0.7.0 lifecycle contract, retiring legacy shell rerun assertions in favor of the
  structured proof pipeline (resolves issue #8).
- **CI test runner portability:** Fixed bench adapter contract tests to use POSIX-compliant
  `printf` across shell variants (e.g. Ubuntu's dash) and added fallback shims for macOS runners
  lacking `sha256sum`.

## [0.7.0] - 2026-09-22

Baton-parity lifecycle contract and structured evidence pipeline: Bugsweep now enforces
a single-worktree ownership invariant matching the Baton skill, preventing worktree and branch
sprawl across multi-agent audits. Every Bugsweep invocation owns exactly one RUN_DIR, worktree,
and branch; subagents (Hunters, Skeptics, Referees) and resumed sessions reuse that exact worktree
and never call preflight themselves. Concurrent sibling audits require explicit recorded isolation
justification.

### Added

- **Baton-parity worktree reuse contract.** SKILL.md and lifecycle specifications now explicitly
  restrict preflight to invocation roots; internal phases, subagents, and resumptions reuse the
  existing worktree, eliminating worktree sprawl.
- **Concurrent isolation guards.** Sibling runs running concurrently must record their isolation reason,
  owner, base SHA, branch, and retirement trigger before creation.
- **Unified quality gate workflow.** Added `scripts/quality-check.sh` covering pytest unit test coverage
  floors, installer verification, Bats lifecycle and install contracts, and ShellCheck in a single pass.
- **Structured evidence pipeline.** Unified models and parsers for execution events, review evidence,
  terminal lifecycle states, and fix verification receipts.

### Changed

- **Installer provenance and versioning.** Updated version tracking to v0.7.0 with reproducible
  commit-bound installation and recovery.
- **Audit closeout contract verification.** Expanded automated Bats contract coverage to assert single-worktree
  reuse across subagents, artifact checkpoint handling, mutation budgeting, and verified tracker readback.

### Fixed

- **Worktree sprawl during subagent audits.** Subagents no longer create redundant worktrees or branches.
- **Git cache tracking.** Removed lingering tracked bytecode (`.pyc`) files and strengthened `.gitignore`
  with `.worktrees/`, `.serena/`, and Python cache patterns.

## [0.6.0] - 2026-08-29

The closed-loop milestone: Bugsweep now finishes each run by locally landing verified fixes
or recording unresolved work with recovery evidence, then proving that its exact temporary
branch and worktree are gone. Path-scoped runs retain their selected scope throughout the
coverage and priority pipeline.

### Changed

- **Runs now close the operational loop.** `finalize.sh` is an artifact checkpoint, followed
  by idempotent tracker upserts, local integration of verified fixes or recovery escrow, and
  exact branch/worktree readback. Temporary branches no longer serve as a review queue.
- **Discovery continues after the fix cap.** Reaching the mutation budget switches the
  remainder to detect-and-record mode instead of abandoning the planned hunt frontier.
- **Fixes stage narrowly and approval precedes mutation.** Flaky or unchecked fixes are
  tracker-routed rather than auto-landed.

### Fixed

- **Cleanup no longer infers ownership from `bugsweep/*`.** The cleanup command requires an
  exact branch and no longer prunes older prefix-matching refs, preventing it from touching
  user-owned or concurrent branches.
- **Scope, Referee, tracker, and terminal-state contradictions were removed.** Path-scoped
  runs now keep path-scoped coverage, fix modes require a Referee, and a run cannot report
  success while its exact Git resources remain.

## [0.5.0] - 2026-07-09

The priority-intelligence milestone: Bugsweep now combines live repository evidence with
durable outcome history to decide where an adversarial hunt should start, while preserving
whole-repository scope and the same Hunter → Skeptic → Referee proof gate. This release also
hardens multi-agent execution, verification, teardown, and the public documentation surface.

### Added

- **Local-first priority intelligence.** A deterministic `priority-context.json` combines
  current tracked-file changes, completed-hunt content drift, repair/revert history, mapped
  baseline failures, reachability, prior Bugsweep evidence, common-root local bug records,
  configured critical paths, and an optional provider-neutral signal inbox. External signals
  require stable provenance and freshness, report health/unmapped counts, and may contribute
  only bounded structured user-impact facts. Every target carries a factor breakdown and
  `why_now`; signals change investigation order only and never confirmation/fix authority or
  the configured tracked-file scope.
- **Auditable priority application and reporting.** `priority-application.json` records actual
  promoted batches/files and skipped candidates after scope and budget verification. The full
  reducer carries that receipt, target outcomes, signal health, unmapped context, and attributed
  yield into `run-summary.json.priority`; `finalize.sh` renders the same data as a deterministic
  report section rather than model-authored prose.
- **Priority outcome observability.** Append-only `priority-outcomes.jsonl` episodes and bounded
  `signal_yield` aggregates connect reason codes to investigated/confirmed/rejected/no-finding
  outcomes only when finding events explicitly cite the closed reason code. Unlinked same-file
  outcomes remain `unattributed`, preventing coincident bugs from inflating a signal's yield.
  These observations never automatically change weights, proof thresholds, or permissions.
- **Stronger detection evidence.** Recall mode surfaces plausible near-misses without making them
  fix-eligible; high/critical findings can use K-vote majority adjudication; executable repros
  are additive evidence for fix gating rather than a shortcut around adversarial confirmation.
- **Concurrent frontier ownership.** An atomic claim registry partitions batches across isolated
  subagents, while collision-free run IDs keep their durable coverage and learning episodes
  distinct.
- **Operator and NightShift contracts.** Per-run rollup digests, deterministic nightshift
  guardrails, and the multi-subagent playbook give schedulers a bounded, machine-readable way to
  coordinate repeated runs.
- **Git-history risk priors.** Bounded churn, repair, and revert history can break ties inside the
  coverage frontier without outranking confirmed Bugsweep evidence.

### Changed

- **Modeling and audit coverage are distinct.** Architecture context progress now lives in
  `recon.json.modeled`; `covered` and durable content fingerprints are written only after a
  batch completes Hunter → Skeptic → Referee. This prevents context modeling from being
  mistaken for a completed bug audit and makes changed-since-hunt learning truthful.
- **Priority promotions are work-budgeted.** Newly promoted deferred work must fit both a batch
  cap and a total-file cap, and the existing critical coverage frontier stays ahead of promoted
  work. Explanation-length tuning no longer changes a target's score.
- **Exact coverage fails closed without Python 3.** The audit checkpoint leaves coverage
  untouched and finalizes with incomplete output; the degraded summary remains schema-valid,
  underreports coverage as zero, and does not claim full priority outcomes.
- **Verification is isolated and failure-aware.** Flaky reruns execute from isolated snapshots,
  and per-check failure counts prevent an existing failure from masking a new regression with the
  same check name.

### Fixed

- **Finalize and teardown stay honest under degraded conditions.** No-Python handoffs remain valid
  JSON, real reports cannot be mistaken for stale stubs, live leases are checked across all runs,
  and cleanup reports infrastructure failures instead of claiming a successful reap.
- **GitHub Pages deploys only the public site artifact.** A dedicated workflow skips malformed
  benchmark gitlinks and publishes `docs/` directly, replacing the legacy recursive-submodule
  checkout that left the project page at 404.

### Security

- **Command injection via `state.env` (bugsweep-06y).** A run started on a
  maliciously-named git branch (e.g. `x$(...)`, which git permits) could execute
  arbitrary shell: `preflight.sh` wrote the branch name raw into `state.env` and
  several scripts `source` it. Values are now single-quote-escaped on write
  (`_bsw_env_kv`), and the worktree reaper — which reads other runs' `state.env`
  files — decodes them as pure text (`_bsw_state_env_get`, no `source`/`eval`),
  so hostile, legacy, or tampered files are inert. The preflight ledger line is
  JSON-escaped so a `"` in a branch name can't break it.

## [0.4.0] - 2026-07-08

The overnight-orchestrator milestone: bugsweep grows from a single-run bug hunter into a
fleet a headless scheduler can drive unattended and tear down cleanly. The trust contract is
unchanged — the core run still never touches remotes, and you are still the only merge gate.

### Added

- **Deterministic, schema-valid `run-summary.json` (bugsweep-mu3).** `finalize.sh` always
  writes `<RUN_DIR>/run-summary.json` (reduced by `scripts/summarize.sh` against
  `schemas/run-summary.schema.json`) so a scheduler can branch on JSON — status, coverage,
  severity counts, and fixed/quarantined/confirmed-unfixed findings — instead of parsing
  model prose. If the full reduction can't run, a minimal schema-valid summary with
  `"degraded": true` is emitted instead; the summary always exists after finalize.
- **Run-summary enrichment + cross-run aggregation (bugsweep-xdw).** Adds
  `root_cause_clusters`, a `follow_up` "where to look next" frontier, and
  `scripts/aggregate-summaries.sh` to fold findings across runs (all backward-compatible
  optional fields).
- **Worktree isolation for concurrent runs (bugsweep-p74).** `preflight.sh --worktree`
  checks the run out into an isolated linked git worktree so multiple sibling subagents can
  hunt one repo at once without colliding — and without ever touching the user's checkout.
- **Incremental, checkpointed context-build with a deterministic batch plan (bugsweep-e1r).**
- **Optional static-analyzer seeding (bugsweep-042), off by default.** `scripts/analyzers.sh`
  runs installed off-the-shelf analyzers (semgrep, gosec, bandit, …) pre-hunt as one more
  corroboration signal for the Referee — never a replacement for adversarial review.
- **Serialized, re-verifying multi-branch merge (bugsweep-5e8).** `scripts/integrate.sh`
  lands an ordered list of already-verified fix branches into a target one at a time,
  re-running the quality gate after each merge and stopping cleanly on the first failure.
- **A deadline that always finalizes (bugsweep-5ft).** The runtime cap is a hard checkpoint
  the loop honors every iteration; hitting it routes straight to `finalize.sh` so a run that
  runs out of time still restores the branch and writes its report, summary, and handoff.
- **GitHub Pages marketing page (`docs/index.html`) + README "Overnight orchestrator"
  section** documenting the above.

### Changed

- **Flaky-aware revert (bugsweep-ml7).** Trust-contract rule 5's regression check now reruns
  a newly-failing test `.verify.flaky_reruns` times (default 3); only a strict majority of
  passing reruns reclassifies it FLAKY and skips the revert. The reruns share the run's
  tree/environment (not full isolation), so any fix that lands flaky is surfaced loudly in
  `flaky.jsonl`, the ledger, and the summary — never silently.
- **Concurrency hardening (bugsweep-re9).** Lease heartbeat plus single-winner stale-lock
  adoption so concurrent runs never double-claim or serialize on a dead lock.

### Fixed

- **Crash-safe teardown (bugsweep-8d0).** The optional worktree/branch reaper reclaims only
  on positive evidence a run is dead or done (a `.finalized` sentinel or an expired lease);
  anything dirty, unmerged, or ambiguous is preserved and reported, never guessed away.
  Closes seven data-loss paths found in adversarial re-review (lease-before-add, pinned
  target resolution, vanished-dir, gitignored-content, and live-sibling reap).

## [0.3.1] - 2026-06-03

### Added

- Post-finalize continuation contract for autonomous runs: Step 5 now ends with one
  compound `do it` action covering land, target-branch proof, safe push, configured smoke
  checks, remote read-back, and cleanup.
- `finalize.sh` now writes `<RUN_DIR>/post-finalize-handoff.json` with branch, report,
  fix-commit, quality-gate, smoke-test, push-policy, cleanup-policy, deletion-proof, and
  read-back state for parent agents.
- Bats integration tests for cleanup branch deletion, linked worktree handling, conflicts,
  protected targets, Bash 3.2 syntax, and portability guardrails.

### Changed

- `scripts/bugsweep-cleanup.sh` now deletes `bugsweep/*` branches only after containment
  proof, removes clean linked worktrees when they block deletion, preserves dirty linked
  worktrees, and emits stable `CLEANUP_RESULT=...` / `BRANCH_*` / `WORKTREE_REMOVED=...`
  result lines.
- `--autonomous` now stops at the same explicit post-finalize continuation gate instead of
  treating invocation as implicit merge/push/delete authorization.

## [0.3.0] - 2026-05-31

### Added

- **`--autonomous` mode auto-lands fixes end-to-end.** When invoked with `--autonomous`,
  the run now completes fully: fix commits are merged into the original branch with
  `--no-ff`, pushed to remote, and the bugsweep branch is deleted. Previously, `--autonomous`
  stopped at a throwaway branch and required a manual merge step. The invocation itself is
  the merge+push authorization; non-autonomous modes (`--fix`, `--approve`, detect-only)
  still use the human handoff as before. If the push fails (no remote or insufficient
  access), the local merge is preserved and a `git push` is all that remains. If the merge
  fails (rare; concurrent work landed conflicting changes), the branch is preserved and
  the normal handoff is presented.
- **`BUGSWEEP_MODE` written to `state.env` at preflight.** `preflight.sh` now accepts
  `--mode <mode>` and persists it so mode survives context resets — `finalize.sh` reads
  it directly from `state.env` and does not rely on the model remembering the invocation
  flag after a long unattended run.

## [0.2.0] - 2026-05-30

### Added

- **`scripts/bugsweep-prepare.sh` — activity-aware dirty-tree handling for unattended
  loops.** Runs before the sweep. If the tree is dirty it judges whether the work is active
  or stale: an in-progress git op or a recently-touched file makes it **defer** (exit 10,
  run skipped) so another session can finish; work idle past a threshold (default 2h) is
  **committed as-is to close the tree** so the sweep proceeds. Never parks, never
  accumulates, never discards; refuses to auto-commit onto a protected branch. Configurable
  via `BUGSWEEP_DIRTY_POLICY` / `BUGSWEEP_IDLE_SECONDS`.
- **`scripts/bugsweep-cleanup.sh` — optional post-run merge gate.** Automates the human
  merge gate for repeatable/scheduled runs: merges the verified fix branch into a branch you
  choose (optional re-test first), deletes it, and prunes old abandoned `bugsweep/*`
  branches so unattended runs don't leave a pile behind. Uses only plain git, runs after
  `finalize.sh`, and stays outside the trust contract — the skill itself still never merges
  or deletes. Refuses to act on a dirty tree or a protected branch unless explicitly forced.
- **`references/autonomous-maintenance.md`** — a recipe for repeatable, unattended runs: the
  copy-paste prompt with placeholders, cleanup settings, and headless scheduling notes
  (including that slash skills aren't available in `claude -p` mode, so the task is
  described instead).
- **Bench harness (`bench/`).** Full 4-track evaluation framework: 9-CVE detection corpus,
  bugsweep + baseline runner adapters, cross-model LLM judge (format-robust, location-aware),
  precision track scorer, leaderboard renderer, and container isolation via Docker + egress
  proxy. 197 tests covering scorer, runner, corpus, and renderer.
- **`--update` flag + passive staleness check in `install.sh`.** `install.sh --update`
  re-runs the installer to pull the latest version. Passive staleness warnings on every
  invocation when a newer tag is available.

### Fixed

- Skeptic over-conservatism calibrated — weak-grounds rejection brought into correct range.
- Stale-branch accumulation loop: `SKILL.md` now includes Step 0 stale-branch check and
  Step 5 land-or-discard handoff.
- Bash 3.2 compatibility for `bugsweep-cleanup.sh` (macOS default shell).

## [0.1.0] - 2026-05-24

First public release. bugsweep is a Claude Code and Codex skill that finds — and,
when you let it, fixes — real runtime bugs in a codebase, safely enough to run
unattended.

### Added

- **Adversarial review pipeline.** Every candidate finding runs a Hunter → Skeptic →
  Referee gauntlet so the model never rubber-stamps its own findings, keeping the
  false-positive rate low.
- **Whole-repo context model.** Builds a distilled architecture model — trust
  boundaries, sensitive sinks, and the call chains into them — to catch cross-file
  and architectural bugs, not just local ones.
- **Stack-aware research priming.** Detects languages and frameworks and primes the
  hunt with curated, per-stack anti-pattern catalogs (with optional, off-by-default
  web research for version-specific advisories).
- **Coverage-first cross-run state.** Not a diff scanner — every file is always in
  scope. Cross-run state in `.bugsweep/state/` tracks which files were audited at the
  current catalog version and prioritizes the rest.
- **Autonomous auto-fix with safety rails.** Fixes land on a throwaway
  `bugsweep/<timestamp>` branch, one commit per bug, with tests re-run after each fix
  and automatic revert on any regression. bugsweep never touches your branch, never
  pushes, never merges, never deletes files.
- **Context continuity.** All progress is persisted to disk so long unattended runs
  survive working-memory resets without losing findings, fixes, or coverage.
- **Deterministic safety layer.** The irreversible git operations (branch, stash,
  revert) live in short, auditable shell scripts in `scripts/`, not in the AI's
  judgment.
- **Universal installer.** One command installs for Claude Code, Codex, or both, with
  in-place updates.
- **Version-pinned installs.** `install.sh --version vX.Y.Z` checks out a tagged
  release instead of tracking `main`.

[Unreleased]: https://github.com/shanemhamilton/bugsweep/compare/v0.8.1...HEAD
[0.8.1]: https://github.com/shanemhamilton/bugsweep/compare/v0.8.0...v0.8.1
[0.8.0]: https://github.com/shanemhamilton/bugsweep/compare/v0.7.1...v0.8.0
[0.7.1]: https://github.com/shanemhamilton/bugsweep/compare/v0.7.0...v0.7.1
[0.7.0]: https://github.com/shanemhamilton/bugsweep/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/shanemhamilton/bugsweep/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/shanemhamilton/bugsweep/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/shanemhamilton/bugsweep/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/shanemhamilton/bugsweep/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/shanemhamilton/bugsweep/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/shanemhamilton/bugsweep/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/shanemhamilton/bugsweep/releases/tag/v0.1.0
