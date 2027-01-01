#!/usr/bin/env bash
# Apply xq-sdlc framework files from an extracted bundle tree to a consumer repo.
# Invoked by install.sh / update.sh after download+extract. Do not run directly from curl.
set -euo pipefail

FRAMEWORK_ROOT="${XQ_FRAMEWORK_ROOT:?XQ_FRAMEWORK_ROOT required}"
TARGET_ROOT="${XQ_TARGET_ROOT:?XQ_TARGET_ROOT required}"
DRY_RUN="${XQ_DRY_RUN:-0}"
FORCE_FIRST_INSTALL="${XQ_FORCE_FIRST_INSTALL:-0}"

XQ_HOOKS_SUBDIR='.claude/hooks/xq-sdlc'
XQ_TEMPLATES_SUBDIR='.claude/xq-sdlc/templates'
XQ_DOCS_SUBDIR='.claude/xq-sdlc/docs'
XQ_SKILLS_PREFIX='.claude/skills'
MANIFEST_REL='.xq-sdlc/manifest'
VERSION_REL='.xq-sdlc/VERSION'
CONFIG_REL='.xq-sdlc/config.yml'
SETTINGS_REL='.claude/settings.json'
XQ_HOOK_MARKER='.claude/hooks/xq-sdlc'

error() {
  printf 'xq-sdlc apply: %s\n' "$1" >&2
  exit 1
}

command -v jq >/dev/null 2>&1 || error 'jq is required (for .claude/settings.json merge)'

DIRTY=0
read_bundled_version() {
  local vf="$1"
  [ -f "$vf" ] || return 1
  SOURCE_TAG="$(grep -E '^tag: ' "$vf" 2>/dev/null | sed 's/^tag: //' | head -1)"
  SOURCE_SHA="$(grep -E '^commit: ' "$vf" 2>/dev/null | sed 's/^commit: //' | head -1)"
  [ -n "$SOURCE_TAG" ] && [ -n "$SOURCE_SHA" ]
}

VERSION_FILE=''
for candidate in VERSION FRAMEWORK_VERSION; do
  if [ -f "$FRAMEWORK_ROOT/$candidate" ]; then
    VERSION_FILE="$FRAMEWORK_ROOT/$candidate"
    break
  fi
done

if [ -n "$VERSION_FILE" ] && read_bundled_version "$VERSION_FILE"; then
  grep -qE '^dirty: true' "$VERSION_FILE" 2>/dev/null && DIRTY=1
elif SOURCE_SHA="$(git -C "$FRAMEWORK_ROOT" rev-parse HEAD 2>/dev/null)"; then
  SOURCE_TAG="$(git -C "$FRAMEWORK_ROOT" describe --tags --always --dirty 2>/dev/null || true)"
  [ -n "$SOURCE_TAG" ] || error 'cannot determine xq-sdlc version from git describe'
  if ! git -C "$FRAMEWORK_ROOT" diff --quiet HEAD -- 2>/dev/null \
    || ! git -C "$FRAMEWORK_ROOT" diff --cached --quiet HEAD -- 2>/dev/null; then
    DIRTY=1
  fi
else
  error "missing VERSION in framework bundle: $FRAMEWORK_ROOT"
fi

SKILLS_SRC="$FRAMEWORK_ROOT/skills"
HOOKS_SRC="$FRAMEWORK_ROOT/hooks"
TEMPLATES_SRC="$FRAMEWORK_ROOT/templates"
HOOKS_JSON_SRC="$HOOKS_SRC/hooks.json"
CONFIG_TEMPLATE_SRC="$TEMPLATES_SRC/config.yml"
ARTIFACTS_DOC_SRC="$FRAMEWORK_ROOT/docs/artifacts.md"

[ -d "$SKILLS_SRC" ] || error "missing skills/: $SKILLS_SRC"
[ -d "$HOOKS_SRC" ] || error "missing hooks/: $HOOKS_SRC"
[ -d "$TEMPLATES_SRC" ] || error "missing templates/: $TEMPLATES_SRC"
[ -f "$HOOKS_JSON_SRC" ] || error 'missing hooks/hooks.json'
[ -f "$CONFIG_TEMPLATE_SRC" ] || error 'missing templates/config.yml'
[ -f "$ARTIFACTS_DOC_SRC" ] || error 'missing docs/artifacts.md'
jq empty <"$HOOKS_JSON_SRC" 2>/dev/null || error 'invalid JSON in source hooks/hooks.json'

SUMMARY_CREATED=''
SUMMARY_UPDATED=''
SUMMARY_REMOVED=''
SUMMARY_PRESERVED=''
SUMMARY_UNCHANGED=''
SUMMARY_NOTES=''

append_line() {
  local var="$1"
  local line="$2"
  eval "if [ -z \"\${$var}\" ]; then $var=\$line; else $var=\$(printf '%s\\n%s' \"\${$var}\" \"\$line\"); fi"
}

check_symlink() {
  local path="$1"
  [ ! -L "$path" ] && return 0
  local dest abs base
  dest="$(readlink "$path")"
  if [ "${dest#/}" = "$dest" ]; then
    base="$(cd "$(dirname "$path")" && pwd)"
    abs="$base/$dest"
  else
    abs="$dest"
  fi
  abs="$(cd "$(dirname "$abs")" 2>/dev/null && pwd)/$(basename "$abs")" || error "symlink target invalid: $path"
  case "$abs" in
    "$TARGET_ROOT"|"$TARGET_ROOT"/*) ;;
    *) error "symlink escapes target repo: $path -> $dest" ;;
  esac
}

files_equal() {
  [ -f "$1" ] && [ -f "$2" ] && cmp -s "$1" "$2"
}

find_hook_files() {
  find "$HOOKS_SRC" -type f \
    ! -name 'hooks.json' \
    ! -name 'README.md' \
    ! -name 'test_hooks.py' \
    ! -path '*/__pycache__/*'
}

hook_install_relpath() {
  local src="$1"
  local tail="${src#"$HOOKS_SRC"/}"
  tail="${tail#xq-sdlc/}"
  printf '%s/%s' "$XQ_HOOKS_SUBDIR" "$tail"
}

copy_file() {
  local src="$1"
  local dest="$2"
  check_symlink "$src"
  [ "$DRY_RUN" -eq 0 ] || return 0
  mkdir -p "$(dirname "$dest")"
  cp -f "$src" "$dest"
}

copy_maybe_exec() {
  local src="$1"
  local dest="$2"
  copy_file "$src" "$dest"
  if [ "$DRY_RUN" -eq 0 ] && { [ -x "$src" ] || case "$src" in *.sh|*.py) true ;; *) false ;; esac; }; then
    chmod +x "$dest" 2>/dev/null || true
  fi
}

record_copy() {
  local src="$1"
  local dest="$2"
  local rel="$3"
  if [ ! -f "$dest" ]; then
    copy_file "$src" "$dest"
    append_line SUMMARY_CREATED "$rel"
  elif files_equal "$src" "$dest"; then
    append_line SUMMARY_UNCHANGED "$rel"
  else
    copy_file "$src" "$dest"
    append_line SUMMARY_UPDATED "$rel"
  fi
}

ensure_gitignore_entries() {
  local gi="$TARGET_ROOT/.gitignore"
  local header='# xq-sdlc local state (hooks)'
  local -a missing=()
  local line
  for line in \
    '.xq-sdlc/last-verify.json' \
    '.xq-sdlc/stop-gate-state.json' \
    '.xq-sdlc/active-feature'; do
    grep -Fxq "$line" "$gi" 2>/dev/null || missing+=("$line")
  done
  [ "${#missing[@]}" -gt 0 ] || return 0
  if [ "$DRY_RUN" -eq 1 ]; then
    append_line SUMMARY_UPDATED '.gitignore (xq-sdlc local state lines)'
    return 0
  fi
  if [ ! -f "$gi" ]; then
    printf '%s\n' "$header" "${missing[@]}" >"$gi"
    append_line SUMMARY_CREATED '.gitignore'
    return 0
  fi
  [ -z "$(tail -c1 "$gi")" ] || printf '\n' >>"$gi"
  grep -Fxq "$header" "$gi" || printf '\n%s\n' "$header" >>"$gi"
  printf '%s\n' "${missing[@]}" >>"$gi"
  append_line SUMMARY_UPDATED '.gitignore'
}

target_ignores() { git -C "$TARGET_ROOT" check-ignore -q --no-index "$1" 2>/dev/null; }

# A consumer rule such as `build/` also matches .claude/skills/build/, which
# silently keeps that skill out of commits. Re-include only the skills affected.
ensure_skills_not_ignored() {
  local gi="$TARGET_ROOT/.gitignore"
  local header='# xq-sdlc skills (keep tracked)'
  local -a missing=()
  local skill_dir rel line ignored
  # If all of .claude/skills is ignored, that is the consumer's choice: only warn below.
  if ! target_ignores "$XQ_SKILLS_PREFIX/.xq-sdlc-probe"; then
    for skill_dir in "$SKILLS_SRC"/*; do
      [ -d "$skill_dir" ] || continue
      rel="$XQ_SKILLS_PREFIX/$(basename "$skill_dir")"
      target_ignores "$rel/SKILL.md" || continue
      for line in "!/$rel/" "!/$rel/**"; do
        grep -Fxq "$line" "$gi" 2>/dev/null || missing+=("$line")
      done
    done
  fi
  if [ "${#missing[@]}" -gt 0 ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
      append_line SUMMARY_UPDATED '.gitignore (re-include ignored xq-sdlc skills)'
      return 0
    fi
    [ ! -s "$gi" ] || [ -z "$(tail -c1 "$gi")" ] || printf '\n' >>"$gi"
    grep -Fxq "$header" "$gi" 2>/dev/null || printf '\n%s\n' "$header" >>"$gi"
    printf '%s\n' "${missing[@]}" >>"$gi"
    append_line SUMMARY_UPDATED '.gitignore (re-include ignored xq-sdlc skills)'
  fi
  ignored="$(printf '%s\n' "$PLANNED_PATHS" | grep . | git -C "$TARGET_ROOT" check-ignore --no-index --stdin 2>/dev/null || true)"
  [ -z "$ignored" ] || append_line SUMMARY_NOTES "WARNING: git ignores these installed files, so they will not be committed:
$ignored"
}

PLANNED_PATHS=''
add_planned() { append_line PLANNED_PATHS "$1"; }

collect_planned_paths() {
  local skill_dir skill_name f
  for skill_dir in "$SKILLS_SRC"/*; do
    [ -d "$skill_dir" ] || continue
    skill_name="$(basename "$skill_dir")"
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      add_planned "$XQ_SKILLS_PREFIX/$skill_name/${f#"$skill_dir"/}"
    done <<EOF
$(find "$skill_dir" -type f ! -name '.gitkeep')
EOF
  done
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    add_planned "$(hook_install_relpath "$f")"
  done <<EOF
$(find_hook_files)
EOF
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    add_planned "$XQ_TEMPLATES_SUBDIR/${f#"$TEMPLATES_SRC"/}"
  done <<EOF
$(find "$TEMPLATES_SRC" -type f ! -name 'README.md')
EOF
  add_planned "$XQ_DOCS_SUBDIR/artifacts.md"
  add_planned "$VERSION_REL"
  add_planned "$MANIFEST_REL"
}

collect_planned_paths

MANIFEST_PATH="$TARGET_ROOT/$MANIFEST_REL"
FIRST_INSTALL=0
if [ "$FORCE_FIRST_INSTALL" -eq 1 ]; then
  FIRST_INSTALL=1
elif [ ! -f "$MANIFEST_PATH" ]; then
  FIRST_INSTALL=1
fi

if [ "$FIRST_INSTALL" -eq 1 ]; then
  conflicts=''
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    [ -e "$TARGET_ROOT/$rel" ] && append_line conflicts "$rel"
  done <<EOF
$PLANNED_PATHS
EOF
  [ -e "$TARGET_ROOT/intent" ] && append_line conflicts 'intent/'
  [ -e "$TARGET_ROOT/$CONFIG_REL" ] && append_line conflicts "$CONFIG_REL"
  [ -z "$conflicts" ] || error "first install conflicts with existing paths:\n$conflicts"
fi

SETTINGS_PATH="$TARGET_ROOT/$SETTINGS_REL"
if [ -f "$SETTINGS_PATH" ]; then
  check_symlink "$SETTINGS_PATH"
  jq empty <"$SETTINGS_PATH" 2>/dev/null || error "invalid JSON in existing $SETTINGS_REL"
fi

XQ_HOOK_ENTRIES="$(jq -c '.hooks // {}' "$HOOKS_JSON_SRC")"
HOOKS_REGISTERED=0
if [ "$XQ_HOOK_ENTRIES" != '{}' ] && [ "$XQ_HOOK_ENTRIES" != 'null' ]; then
  event_count="$(jq '[.[] | select(length > 0)] | length' <<<"$XQ_HOOK_ENTRIES")"
  [ "$event_count" -gt 0 ] && HOOKS_REGISTERED=1
fi
[ "$HOOKS_REGISTERED" -eq 1 ] || append_line SUMMARY_NOTES 'No xq-sdlc hook entries in source hooks/hooks.json; hook registration skipped.'

merge_settings_to_temp() {
  local existing_file="$1"
  local xq_hooks_json="$2"
  local tmp_out
  tmp_out="$(mktemp "${TMPDIR:-/tmp}/xq-sdlc-settings.XXXXXX")"
  local base='{}'
  [ -f "$existing_file" ] && base="$(cat "$existing_file")"
  jq -c --argjson xq "$xq_hooks_json" --arg marker "$XQ_HOOK_MARKER" '
    def scrub_event($ev):
      if ($ev | type) != "array" then $ev else
        [$ev[] | if (.hooks? | type) == "array" then
          .hooks |= map(select((.command? // "") | contains($marker) | not))
          | select(.hooks | length > 0)
        else . end]
      end;
    . as $root
    | (($root.hooks // {}) | to_entries | map(.value = scrub_event(.value)) | from_entries) as $cleaned
    | ($cleaned | reduce ($xq | to_entries[]) as $e (.;
        .[$e.key] = ((if .[$e.key] then .[$e.key] else [] end) + $e.value)
      )) as $merged
    | $root | .hooks = $merged
  ' <<<"$base" >"$tmp_out" || error 'failed to merge hooks into .claude/settings.json'
  printf '%s' "$tmp_out"
}

for skill_dir in "$SKILLS_SRC"/*; do
  [ -d "$skill_dir" ] || continue
  skill_name="$(basename "$skill_dir")"
  while IFS= read -r src; do
    [ -n "$src" ] || continue
    rel="$XQ_SKILLS_PREFIX/$skill_name/${src#"$skill_dir"/}"
    record_copy "$src" "$TARGET_ROOT/$rel" "$rel"
  done <<EOF
$(find "$skill_dir" -type f ! -name '.gitkeep')
EOF
done

while IFS= read -r src; do
  [ -n "$src" ] || continue
  rel="$(hook_install_relpath "$src")"
  dest="$TARGET_ROOT/$rel"
  if [ ! -f "$dest" ]; then
    copy_maybe_exec "$src" "$dest"
    append_line SUMMARY_CREATED "$rel"
  elif files_equal "$src" "$dest"; then
    append_line SUMMARY_UNCHANGED "$rel"
  else
    copy_maybe_exec "$src" "$dest"
    append_line SUMMARY_UPDATED "$rel"
  fi
done <<EOF
$(find_hook_files)
EOF

while IFS= read -r src; do
  [ -n "$src" ] || continue
  rel="$XQ_TEMPLATES_SUBDIR/${src#"$TEMPLATES_SRC"/}"
  record_copy "$src" "$TARGET_ROOT/$rel" "$rel"
done <<EOF
$(find "$TEMPLATES_SRC" -type f ! -name 'README.md')
EOF

record_copy "$ARTIFACTS_DOC_SRC" "$TARGET_ROOT/$XQ_DOCS_SUBDIR/artifacts.md" "$XQ_DOCS_SUBDIR/artifacts.md"

if [ ! -d "$TARGET_ROOT/intent" ]; then
  [ "$DRY_RUN" -eq 0 ] && mkdir -p "$TARGET_ROOT/intent"
  append_line SUMMARY_CREATED 'intent/'
else
  append_line SUMMARY_PRESERVED 'intent/'
fi

if [ ! -f "$TARGET_ROOT/$CONFIG_REL" ]; then
  copy_file "$CONFIG_TEMPLATE_SRC" "$TARGET_ROOT/$CONFIG_REL"
  append_line SUMMARY_CREATED "$CONFIG_REL"
else
  append_line SUMMARY_PRESERVED "$CONFIG_REL"
fi

ensure_gitignore_entries
ensure_skills_not_ignored

if [ "$HOOKS_REGISTERED" -eq 1 ]; then
  tmp_settings="$(merge_settings_to_temp "$SETTINGS_PATH" "$XQ_HOOK_ENTRIES")"
  if [ -f "$SETTINGS_PATH" ] && cmp -s "$SETTINGS_PATH" "$tmp_settings"; then
    append_line SUMMARY_UNCHANGED "$SETTINGS_REL"
  else
    [ "$DRY_RUN" -eq 0 ] && { mkdir -p "$(dirname "$SETTINGS_PATH")"; cp -f "$tmp_settings" "$SETTINGS_PATH"; }
    if [ -f "$SETTINGS_PATH" ]; then
      append_line SUMMARY_UPDATED "$SETTINGS_REL"
    else
      append_line SUMMARY_CREATED "$SETTINGS_REL"
    fi
  fi
  rm -f "$tmp_settings"
fi

VERSION_TEXT="tag: ${SOURCE_TAG}"$'\n'"commit: ${SOURCE_SHA}"$'\n'
[ "$DIRTY" -eq 0 ] || { VERSION_TEXT="${VERSION_TEXT}dirty: true"$'\n'; append_line SUMMARY_NOTES 'Source bundle marked dirty.'; }
VERSION_PATH="$TARGET_ROOT/$VERSION_REL"
if [ -f "$VERSION_PATH" ] && printf '%s' "$VERSION_TEXT" | cmp -s - "$VERSION_PATH"; then
  append_line SUMMARY_UNCHANGED "$VERSION_REL"
else
  if [ "$DRY_RUN" -eq 0 ]; then
    mkdir -p "$(dirname "$VERSION_PATH")"
    printf '%s' "$VERSION_TEXT" >"$VERSION_PATH"
  fi
  if [ -f "$VERSION_PATH" ]; then append_line SUMMARY_UPDATED "$VERSION_REL"; else append_line SUMMARY_CREATED "$VERSION_REL"; fi
fi

NEW_MANIFEST="$PLANNED_PATHS"
if [ "$FIRST_INSTALL" -eq 0 ] && [ -f "$MANIFEST_PATH" ]; then
  while IFS= read -r old_rel; do
    [ -n "$old_rel" ] || continue
    printf '%s\n' "$PLANNED_PATHS" | grep -Fxq "$old_rel" && continue
    old_path="$TARGET_ROOT/$old_rel"
    if [ -f "$old_path" ]; then
      [ "$DRY_RUN" -eq 0 ] && rm -f "$old_path"
      append_line SUMMARY_REMOVED "$old_rel"
    fi
  done <"$MANIFEST_PATH"
fi

if [ -f "$MANIFEST_PATH" ] && printf '%s\n' "$NEW_MANIFEST" | cmp -s - "$MANIFEST_PATH"; then
  append_line SUMMARY_UNCHANGED "$MANIFEST_REL"
else
  if [ "$DRY_RUN" -eq 0 ]; then
    mkdir -p "$(dirname "$MANIFEST_PATH")"
    printf '%s\n' "$NEW_MANIFEST" >"$MANIFEST_PATH"
  fi
  if [ -f "$MANIFEST_PATH" ]; then append_line SUMMARY_UPDATED "$MANIFEST_REL"; else append_line SUMMARY_CREATED "$MANIFEST_REL"; fi
fi

append_line SUMMARY_PRESERVED 'CLAUDE.md (repo root, if present)'
append_line SUMMARY_PRESERVED '.claude/settings.local.json (if present)'

print_section() {
  [ -n "$2" ] || return 0
  printf '\n%s\n%s\n' "$1" "$2"
}

SUMMARY_TITLE="${XQ_SUMMARY_TITLE:-=== xq-sdlc install summary ===}"
printf '\n%s\n' "$SUMMARY_TITLE"
[ "$DRY_RUN" -eq 1 ] && printf 'DRY RUN — no files written.\n'
printf 'Target: %s\nSource version: %s (%s)\n' "$TARGET_ROOT" "$SOURCE_TAG" "$SOURCE_SHA"
print_section 'Created:' "$SUMMARY_CREATED"
print_section 'Updated:' "$SUMMARY_UPDATED"
print_section 'Removed:' "$SUMMARY_REMOVED"
print_section 'Preserved:' "$SUMMARY_PRESERVED"
print_section 'Unchanged:' "$SUMMARY_UNCHANGED"
print_section 'Notes:' "$SUMMARY_NOTES"
printf '\nNext: run the setup skill in Claude Code to configure build, test, and lint, then review changes in git.\n'