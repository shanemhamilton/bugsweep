#!/usr/bin/env bats
# Real Git/installer integration, entirely inside a local fixture.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd -P)"
  FIXTURE="$(mktemp -d)"
  FIXTURE="$(cd "$FIXTURE" && pwd -P)"
  REMOTE="$FIXTURE/source"
  CANONICAL_ORIGIN=https://github.com/shanemhamilton/bugsweep.git
  mkdir -p "$REMOTE/scripts" "$REMOTE/config"
  git init -q --initial-branch=main "$REMOTE"
  git -C "$REMOTE" config user.name fixture
  git -C "$REMOTE" config user.email fixture@example.invalid
  printf '#!/usr/bin/env bash\n# Legacy fixture installer\n' > "$REMOTE/install.sh"
  printf 'legacy fixture skill\n' > "$REMOTE/SKILL.md"
  printf '0.6.0\n' > "$REMOTE/VERSION"
  printf '{}\n' > "$REMOTE/config/bugsweep.config.json"
  git -C "$REMOTE" add .
  git -C "$REMOTE" commit -qm legacy
  cp "$ROOT/install.sh" "$REMOTE/install.sh"
  cp "$ROOT/scripts/installer_helper.py" "$ROOT/scripts/update-install.sh" "$REMOTE/scripts/"
  printf 'fixture skill\n' > "$REMOTE/SKILL.md"
  printf '0.7.0\n' > "$REMOTE/VERSION"
  printf '{}\n' > "$REMOTE/config/bugsweep.config.json"
  git -C "$REMOTE" add .
  git -C "$REMOTE" commit -qm fixture
  git -C "$REMOTE" -c tag.gpgSign=false tag v0.7.0
  export GIT_CONFIG_COUNT=1
  export GIT_CONFIG_KEY_0="url.file://$REMOTE.insteadOf"
  export GIT_CONFIG_VALUE_0="$CANONICAL_ORIGIN"
  export CLAUDE_SKILLS_DIR="$FIXTURE/claude/skills"
  export CODEX_DIR="$FIXTURE/codex"
  mkdir -p "$CODEX_DIR"
  printf 'User instructions\n' > "$CODEX_DIR/instructions.md"
}

teardown() {
  [ -n "${FIXTURE:-}" ] && rm -rf "$FIXTURE"
}

@test "real installer repeats both hosts preserving config and unrelated registration" {
  run bash "$ROOT/install.sh" --all --version v0.7.0 --json
  [ "$status" -eq 0 ]
  printf '{"custom":true}\n' > "$CODEX_DIR/skills/bugsweep/config/bugsweep.config.json"
  run bash "$ROOT/install.sh" --all --version v0.7.0 --json
  [ "$status" -eq 0 ]
  grep -q '"custom":true' "$CODEX_DIR/skills/bugsweep/config/bugsweep.config.json"
  [ "$(grep -c '^User instructions$' "$CODEX_DIR/instructions.md")" -eq 1 ]
  [ "$(grep -c '^<!-- bugsweep-skill -->$' "$CODEX_DIR/instructions.md")" -eq 1 ]
  [ -z "$(git -C "$CLAUDE_SKILLS_DIR/bugsweep" status --porcelain)" ]
  [ -z "$(find "$FIXTURE/claude" "$CODEX_DIR" -name '.bugsweep.stage.*' -o -name '.bugsweep.backup.*' -o -name '.bugsweep.install-recovery.json')" ]
}

@test "active updater works without executable installer bits and keeps its custom root" {
  run bash "$ROOT/install.sh" --codex --version v0.7.0
  [ "$status" -eq 0 ]
  run bash "$CODEX_DIR/skills/bugsweep/scripts/update-install.sh"
  [ "$status" -eq 0 ]
  [ -f "$CODEX_DIR/skills/bugsweep/install-metadata.json" ]
  [ ! -e "$CLAUDE_SKILLS_DIR/bugsweep" ]
}

@test "installer upgrades after the official branch advances" {
  run bash "$ROOT/install.sh" --claude --version v0.7.0
  [ "$status" -eq 0 ]
  dest="$CLAUDE_SKILLS_DIR/bugsweep"
  printf '{"custom":true}\n' > "$dest/config/bugsweep.config.json"
  printf '0.7.1\n' > "$REMOTE/VERSION"
  git -C "$REMOTE" commit -qam next
  git -C "$REMOTE" -c tag.gpgSign=false tag v0.7.1

  run bash "$ROOT/install.sh" --claude --version v0.7.1
  [ "$status" -eq 0 ]
  [ "$(cat "$dest/VERSION")" = '0.7.1' ]
  [ "$(cat "$dest/config/bugsweep.config.json")" = '{"custom":true}' ]
}

@test "real installer refuses unrelated edits without overwriting them" {
  run bash "$ROOT/install.sh" --codex --version v0.7.0
  [ "$status" -eq 0 ]
  original_head="$(git -C "$CODEX_DIR/skills/bugsweep" rev-parse HEAD)"
  printf 'User-edited skill\n' > "$CODEX_DIR/skills/bugsweep/SKILL.md"
  run bash "$ROOT/install.sh" --codex --version v0.7.0
  [ "$status" -ne 0 ]
  grep -q '^User-edited skill$' "$CODEX_DIR/skills/bugsweep/SKILL.md"
  [ "$(git -C "$CODEX_DIR/skills/bugsweep" rev-parse HEAD)" = "$original_head" ]
  [[ "$output" == *"refusing to replace a modified install"* ]]
}

@test "installer preserves a clean unrelated checkout at the configured destination" {
  dest="$CODEX_DIR/skills/bugsweep"
  git init -q "$dest"
  printf 'Separate project\n' > "$dest/project.txt"
  git -C "$dest" add project.txt
  git -C "$dest" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm project
  original_head="$(git -C "$dest" rev-parse HEAD)"

  run bash "$ROOT/install.sh" --codex --version v0.7.0
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing to replace a non-managed install"* ]]
  [ "$(git -C "$dest" rev-parse HEAD)" = "$original_head" ]
  [ "$(cat "$dest/project.txt")" = 'Separate project' ]
  [ "$(cat "$CODEX_DIR/instructions.md")" = 'User instructions' ]
}

@test "active updater preserves a custom config committed in the installed checkout" {
  run bash "$ROOT/install.sh" --codex --version v0.7.0
  [ "$status" -eq 0 ]
  dest="$CODEX_DIR/skills/bugsweep"
  printf '{"custom":true}\n' > "$dest/config/bugsweep.config.json"
  git -C "$dest" add config/bugsweep.config.json
  git -C "$dest" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm customization
  original_head="$(git -C "$dest" rev-parse HEAD)"

  run bash "$dest/scripts/update-install.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"HEAD differs from recorded commit"* ]]
  [ "$(git -C "$dest" rev-parse HEAD)" = "$original_head" ]
  [ "$(cat "$dest/config/bugsweep.config.json")" = '{"custom":true}' ]
}

@test "active updater preserves a saved branch while HEAD matches the installation record" {
  run bash "$ROOT/install.sh" --codex --version v0.7.0
  [ "$status" -eq 0 ]
  dest="$CODEX_DIR/skills/bugsweep"
  recorded_head="$(git -C "$dest" rev-parse HEAD)"
  git -C "$dest" checkout -qb personal-notes
  printf 'Saved notes\n' > "$dest/notes.txt"
  git -C "$dest" add notes.txt
  git -C "$dest" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm notes
  git -C "$dest" checkout -q --detach "$recorded_head"

  run bash "$dest/scripts/update-install.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *'refs/heads/personal-notes'* ]]
  [ "$(git -C "$dest" show personal-notes:notes.txt)" = 'Saved notes' ]
  [ "$(git -C "$dest" rev-parse HEAD)" = "$recorded_head" ]
}

@test "installer preserves a stash in an otherwise clean checkout" {
  run bash "$ROOT/install.sh" --claude --version v0.7.0
  [ "$status" -eq 0 ]
  dest="$CLAUDE_SKILLS_DIR/bugsweep"
  printf '{"saved":true}\n' > "$dest/config/bugsweep.config.json"
  git -C "$dest" -c user.name=fixture -c user.email=fixture@example.invalid stash push -qm config

  run bash "$ROOT/install.sh" --claude --version v0.7.0
  [ "$status" -ne 0 ]
  [[ "$output" == *'refs/stash'* ]]
  [ "$(git -C "$dest" show refs/stash:config/bugsweep.config.json)" = '{"saved":true}' ]
}

@test "installer preserves a local tag even when its commit is already published" {
  run bash "$ROOT/install.sh" --claude --version v0.7.0
  [ "$status" -eq 0 ]
  dest="$CLAUDE_SKILLS_DIR/bugsweep"
  git -C "$dest" -c tag.gpgSign=false tag local-config-base

  run bash "$ROOT/install.sh" --claude --version v0.7.0
  [ "$status" -ne 0 ]
  [[ "$output" == *'refs/tags/local-config-base'* ]]
  git -C "$dest" show-ref --verify refs/tags/local-config-base
}

@test "installer checks that a tracking ref's commit exists upstream" {
  run bash "$ROOT/install.sh" --claude --version v0.7.0
  [ "$status" -eq 0 ]
  dest="$CLAUDE_SKILLS_DIR/bugsweep"
  recorded_head="$(git -C "$dest" rev-parse HEAD)"
  git -C "$dest" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm local --allow-empty
  saved_head="$(git -C "$dest" rev-parse HEAD)"
  git -C "$dest" update-ref refs/remotes/origin/main "$saved_head"
  git -C "$dest" checkout -q --detach "$recorded_head"

  run bash "$ROOT/install.sh" --claude --version v0.7.0
  [ "$status" -ne 0 ]
  [[ "$output" == *'Git ref tips or reflog commits are unavailable upstream'* ]]
  [ "$(git -C "$dest" rev-parse refs/remotes/origin/main)" = "$saved_head" ]
}

@test "installer preserves a detached commit that is only in the reflog" {
  run bash "$ROOT/install.sh" --claude --version v0.7.0
  [ "$status" -eq 0 ]
  dest="$CLAUDE_SKILLS_DIR/bugsweep"
  recorded_head="$(git -C "$dest" rev-parse HEAD)"
  git -C "$dest" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm local --allow-empty
  saved_head="$(git -C "$dest" rev-parse HEAD)"
  git -C "$dest" checkout -q --detach "$recorded_head"

  run bash "$ROOT/install.sh" --claude --version v0.7.0
  [ "$status" -ne 0 ]
  [[ "$output" == *'Git ref tips or reflog commits are unavailable upstream'* ]]
  [ "$(git -C "$dest" rev-parse 'HEAD@{1}')" = "$saved_head" ]
}

@test "installer upgrades a legacy Bugsweep checkout and registration with its local config" {
  dest="$CODEX_DIR/skills/bugsweep"
  git clone -q "$CANONICAL_ORIGIN" "$dest"
  git -C "$dest" checkout -q --detach HEAD^
  python3 "$ROOT/scripts/installer_helper.py" registration "$CODEX_DIR/instructions.md" "$dest" |
    sed '$d' > "$FIXTURE/legacy-instructions.md"
  cp "$FIXTURE/legacy-instructions.md" "$CODEX_DIR/instructions.md"
  printf '{"legacy":true}\n' > "$dest/config/bugsweep.config.json"

  run bash "$ROOT/install.sh" --codex --version v0.7.0
  [ "$status" -eq 0 ]
  [ "$(cat "$dest/config/bugsweep.config.json")" = '{"legacy":true}' ]
  [ "$(cat "$dest/VERSION")" = '0.7.0' ]
  [ -f "$dest/install-metadata.json" ]
  grep -qxF '<!-- /bugsweep-skill -->' "$CODEX_DIR/instructions.md"
  grep -qxF 'User instructions' "$CODEX_DIR/instructions.md"
}

@test "installer preserves a modern Bugsweep checkout without an installation record" {
  dest="$CODEX_DIR/skills/bugsweep"
  git clone -q "$CANONICAL_ORIGIN" "$dest"

  run bash "$ROOT/install.sh" --codex --version v0.7.0
  [ "$status" -ne 0 ]
  [[ "$output" == *"no metadata or verifiable legacy checkout"* ]]
  [ "$(git -C "$dest" symbolic-ref --short HEAD)" = main ]
  [ ! -e "$dest/install-metadata.json" ]
  [ -z "$(find "$CODEX_DIR/skills" -name '.bugsweep.stage.*')" ]
}

@test "installer resumes after an interrupted activation without losing the old tree" {
  run bash "$ROOT/install.sh" --claude --version v0.7.0
  [ "$status" -eq 0 ]
  dest="$CLAUDE_SKILLS_DIR/bugsweep"
  stage="$CLAUDE_SKILLS_DIR/.bugsweep.stage.interrupted"
  backup="$CLAUDE_SKILLS_DIR/.bugsweep.backup.interrupted"
  journal="$CLAUDE_SKILLS_DIR/.bugsweep.install-recovery.json"
  git clone -q "$REMOTE" "$stage"
  python3 - "$dest" "$stage" "$backup" <<'PY' | python3 "$ROOT/scripts/installer_helper.py" write-transaction "$journal"
import json, sys
print(json.dumps(dict(schema_version=1, destination=sys.argv[1], stage=sys.argv[2],
                      backup=sys.argv[3], original_exists=True, instructions=None,
                      instructions_existed=False, registration_backup="")))
PY
  mv "$dest" "$backup"
  run bash "$ROOT/install.sh" --claude --version v0.7.0 --json
  [ "$status" -eq 0 ]
  [[ "$output" == *'restored-backup'* ]]
  [ -f "$dest/SKILL.md" ]
  [ -f "$stage/SKILL.md" ]
  [ ! -e "$backup" ]
  [ ! -e "$journal" ]
}
