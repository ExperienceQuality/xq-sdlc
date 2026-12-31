#!/usr/bin/env bash
# Smoke test: package assets, install, version-to-version update, preserve consumer paths.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

command -v git >/dev/null 2>&1 || { echo 'git required' >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo 'jq required' >&2; exit 1; }
command -v bash >/dev/null 2>&1 || { echo 'bash required' >&2; exit 1; }

VER_OLD="v9.9.8"
VER_NEW="v9.9.9"

"$REPO_ROOT/scripts/package-release.sh" --version "$VER_OLD"
"$REPO_ROOT/scripts/package-release.sh" --version "$VER_NEW"

TARBALL_OLD="$REPO_ROOT/dist/xq-sdlc-${VER_OLD}.tar.gz"
CHECKSUM_OLD="$REPO_ROOT/dist/xq-sdlc-${VER_OLD}.tar.gz.sha256"
TARBALL_NEW="$REPO_ROOT/dist/xq-sdlc-${VER_NEW}.tar.gz"
CHECKSUM_NEW="$REPO_ROOT/dist/xq-sdlc-${VER_NEW}.tar.gz.sha256"
INSTALL_SH="$REPO_ROOT/dist/install.sh"
UPDATE_SH="$REPO_ROOT/dist/update.sh"

for f in "$TARBALL_OLD" "$CHECKSUM_OLD" "$TARBALL_NEW" "$CHECKSUM_NEW" "$INSTALL_SH" "$UPDATE_SH"; do
  [ -f "$f" ] || { echo "missing release asset: $f" >&2; exit 1; }
done

CONSUMER="$(mktemp -d "${TMPDIR:-/tmp}/xq-sdlc-consumer.XXXXXX")"
INSTALL_LOG="$(mktemp "${TMPDIR:-/tmp}/xq-sdlc-install-log.XXXXXX")"
UPDATE_LOG="$(mktemp "${TMPDIR:-/tmp}/xq-sdlc-update-log.XXXXXX")"
cleanup() { rm -rf "$CONSUMER" "$INSTALL_LOG" "$UPDATE_LOG"; }
trap cleanup EXIT

git -C "$CONSUMER" init -q
git -C "$CONSUMER" config user.email 'smoke@test'
git -C "$CONSUMER" config user.name 'smoke'
touch "$CONSUMER/.gitkeep"
git -C "$CONSUMER" add .gitkeep
git -C "$CONSUMER" commit -q -m 'init'

if ! bash "$INSTALL_SH" --target "$CONSUMER" --version "$VER_OLD" \
  --archive "$TARBALL_OLD" --checksum "$CHECKSUM_OLD" --dry-run >"$INSTALL_LOG"; then
  cat "$INSTALL_LOG" >&2
  echo 'install.sh --dry-run failed' >&2
  exit 1
fi
grep -q '=== xq-sdlc install summary ===' "$INSTALL_LOG" || {
  echo 'install summary missing' >&2
  exit 1
}

bash "$INSTALL_SH" --target "$CONSUMER" --version "$VER_OLD" \
  --archive "$TARBALL_OLD" --checksum "$CHECKSUM_OLD" --yes >/dev/null

[ -f "$CONSUMER/.xq-sdlc/manifest" ] || { echo 'manifest missing after install' >&2; exit 1; }

if bash "$INSTALL_SH" --target "$CONSUMER" --version "$VER_OLD" \
  --archive "$TARBALL_OLD" --checksum "$CHECKSUM_OLD" --yes 2>"$INSTALL_LOG"; then
  echo 'install.sh should refuse existing installation' >&2
  exit 1
fi
grep -q 'update.sh' "$INSTALL_LOG" || { echo 'expected update.sh hint' >&2; exit 1; }

# Consumer-owned paths to preserve across upgrade
cat >"$CONSUMER/.xq-sdlc/config.yml" <<'EOF'
commands:
  build: echo smoke-build
  test: echo smoke-test
  lint: echo smoke-lint
parent_repo: ExperienceQuality/.github
EOF
mkdir -p "$CONSUMER/intent/smoke-feature"
printf 'consumer intent\n' >"$CONSUMER/intent/smoke-feature/intent.md"
printf '# Consumer CLAUDE\n' >"$CONSUMER/CLAUDE.md"

if ! bash "$UPDATE_SH" --target "$CONSUMER" --version "$VER_OLD" \
  --archive "$TARBALL_OLD" --checksum "$CHECKSUM_OLD" >"$UPDATE_LOG" 2>&1; then
  cat "$UPDATE_LOG" >&2
  echo 'update.sh at same version should exit 0' >&2
  exit 1
fi
grep -q 'Already at' "$UPDATE_LOG" || {
  echo 'update early-exit message missing' >&2
  exit 1
}

CONFIG_BEFORE="$(cat "$CONSUMER/.xq-sdlc/config.yml")"
INTENT_BEFORE="$(cat "$CONSUMER/intent/smoke-feature/intent.md")"
CLAUDE_BEFORE="$(cat "$CONSUMER/CLAUDE.md")"

if ! bash "$UPDATE_SH" --target "$CONSUMER" --version "$VER_NEW" \
  --archive "$TARBALL_NEW" --checksum "$CHECKSUM_NEW" --yes >"$UPDATE_LOG" 2>&1; then
  cat "$UPDATE_LOG" >&2
  echo 'version-to-version update failed' >&2
  exit 1
fi

grep -q 'xq-sdlc update summary' "$UPDATE_LOG" || {
  echo 'update summary missing' >&2
  cat "$UPDATE_LOG" >&2
  exit 1
}

INSTALLED_TAG="$(grep -E '^tag: ' "$CONSUMER/.xq-sdlc/VERSION" | sed 's/^tag: //')"
[ "$INSTALLED_TAG" = "$VER_NEW" ] || { echo "expected VERSION tag $VER_NEW, got $INSTALLED_TAG" >&2; exit 1; }

[ "$(cat "$CONSUMER/.xq-sdlc/config.yml")" = "$CONFIG_BEFORE" ] || {
  echo 'config.yml was modified on upgrade' >&2
  exit 1
}
[ "$(cat "$CONSUMER/intent/smoke-feature/intent.md")" = "$INTENT_BEFORE" ] || {
  echo 'intent content was modified on upgrade' >&2
  exit 1
}
[ "$(cat "$CONSUMER/CLAUDE.md")" = "$CLAUDE_BEFORE" ] || {
  echo 'CLAUDE.md was modified on upgrade' >&2
  exit 1
}

jq -e --arg m '.claude/hooks/xq-sdlc' '
  [.hooks | .. | objects | .command? // empty | select(contains($m))] | length > 0
' "$CONSUMER/.claude/settings.json" >/dev/null || {
  echo 'settings.json missing xq-sdlc hook commands after upgrade' >&2
  exit 1
}

echo 'release package smoke test: ok'