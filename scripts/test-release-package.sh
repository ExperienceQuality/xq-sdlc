#!/usr/bin/env bash
# Smoke test: package assets, install via local archive, update at same version exits early.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

command -v git >/dev/null 2>&1 || { echo 'git required' >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo 'jq required' >&2; exit 1; }
command -v bash >/dev/null 2>&1 || { echo 'bash required' >&2; exit 1; }

TEST_VERSION="v9.9.9"
"$REPO_ROOT/scripts/package-release.sh" --version "$TEST_VERSION"

TARBALL="$REPO_ROOT/dist/xq-sdlc-${TEST_VERSION}.tar.gz"
CHECKSUM="$REPO_ROOT/dist/xq-sdlc-${TEST_VERSION}.tar.gz.sha256"
INSTALL_SH="$REPO_ROOT/dist/install.sh"
UPDATE_SH="$REPO_ROOT/dist/update.sh"

for f in "$TARBALL" "$CHECKSUM" "$INSTALL_SH" "$UPDATE_SH"; do
  [ -f "$f" ] || { echo "missing release asset: $f" >&2; exit 1; }
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/xq-sdlc-smoke.XXXXXX")"
CONSUMER="$(mktemp -d "${TMPDIR:-/tmp}/xq-sdlc-consumer.XXXXXX")"
INSTALL_LOG="$(mktemp "${TMPDIR:-/tmp}/xq-sdlc-install-log.XXXXXX")"
UPDATE_LOG="$(mktemp "${TMPDIR:-/tmp}/xq-sdlc-update-log.XXXXXX")"
cleanup() { rm -rf "$WORK" "$CONSUMER" "$INSTALL_LOG" "$UPDATE_LOG"; }
trap cleanup EXIT

tar xzf "$TARBALL" -C "$WORK"
BUNDLE="$WORK/xq-sdlc-${TEST_VERSION}"
[ -f "$BUNDLE/VERSION" ] || { echo 'bundle missing VERSION' >&2; exit 1; }
[ -f "$BUNDLE/scripts/framework-apply.sh" ] || { echo 'bundle missing framework-apply' >&2; exit 1; }
[ ! -f "$BUNDLE/install.sh" ] || { echo 'bundle must not ship install.sh' >&2; exit 1; }
[ ! -d "$BUNDLE/.git" ] || { echo 'bundle must not include .git' >&2; exit 1; }

git -C "$CONSUMER" init -q
git -C "$CONSUMER" config user.email 'smoke@test'
git -C "$CONSUMER" config user.name 'smoke'
touch "$CONSUMER/.gitkeep"
git -C "$CONSUMER" add .gitkeep
git -C "$CONSUMER" commit -q -m 'init'

if ! bash "$INSTALL_SH" --target "$CONSUMER" --version "$TEST_VERSION" \
  --archive "$TARBALL" --checksum "$CHECKSUM" --dry-run >"$INSTALL_LOG"; then
  cat "$INSTALL_LOG" >&2
  echo 'install.sh --dry-run failed' >&2
  exit 1
fi
grep -q '=== xq-sdlc install summary ===' "$INSTALL_LOG" || {
  echo 'install summary missing' >&2
  cat "$INSTALL_LOG" >&2
  exit 1
}

bash "$INSTALL_SH" --target "$CONSUMER" --version "$TEST_VERSION" \
  --archive "$TARBALL" --checksum "$CHECKSUM" --yes >/dev/null

[ -f "$CONSUMER/.xq-sdlc/manifest" ] || { echo 'manifest missing after install' >&2; exit 1; }

if bash "$INSTALL_SH" --target "$CONSUMER" --version "$TEST_VERSION" \
  --archive "$TARBALL" --checksum "$CHECKSUM" --yes 2>"$INSTALL_LOG"; then
  echo 'install.sh should refuse existing installation' >&2
  exit 1
fi
grep -q 'update.sh' "$INSTALL_LOG" || { echo 'expected update.sh hint' >&2; exit 1; }

if ! bash "$UPDATE_SH" --target "$CONSUMER" --version "$TEST_VERSION" \
  --archive "$TARBALL" --checksum "$CHECKSUM" >"$UPDATE_LOG" 2>&1; then
  cat "$UPDATE_LOG" >&2
  echo 'update.sh at same version should exit 0' >&2
  exit 1
fi
grep -q 'Already at' "$UPDATE_LOG" || {
  echo 'update early-exit message missing' >&2
  cat "$UPDATE_LOG" >&2
  exit 1
}

echo 'release package smoke test: ok'