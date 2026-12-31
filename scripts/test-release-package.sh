#!/usr/bin/env bash
# Smoke test: package-release.sh produces an installable tree (no .git in bundle).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

command -v git >/dev/null 2>&1 || { echo 'git required' >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo 'jq required' >&2; exit 1; }
command -v tar >/dev/null 2>&1 || { echo 'tar required' >&2; exit 1; }

TEST_VERSION="v0.0.0-smoke-test"
"$REPO_ROOT/scripts/package-release.sh" "$TEST_VERSION"

TARBALL="$REPO_ROOT/dist/xq-sdlc-${TEST_VERSION}.tar.gz"
[ -f "$TARBALL" ] || { echo "missing tarball: $TARBALL" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/xq-sdlc-smoke.XXXXXX")"
CONSUMER="$(mktemp -d "${TMPDIR:-/tmp}/xq-sdlc-consumer.XXXXXX")"
cleanup() { rm -rf "$WORK" "$CONSUMER"; }
trap cleanup EXIT

tar xzf "$TARBALL" -C "$WORK"
BUNDLE="$WORK/xq-sdlc-${TEST_VERSION}"
[ -f "$BUNDLE/install.sh" ] || { echo 'bundle missing install.sh' >&2; exit 1; }
[ -f "$BUNDLE/VERSION" ] || { echo 'bundle missing VERSION' >&2; exit 1; }
[ ! -d "$BUNDLE/.git" ] || { echo 'bundle must not include .git' >&2; exit 1; }

git -C "$CONSUMER" init -q
git -C "$CONSUMER" config user.email 'smoke@test'
git -C "$CONSUMER" config user.name 'smoke'
touch "$CONSUMER/.gitkeep"
git -C "$CONSUMER" add .gitkeep
git -C "$CONSUMER" commit -q -m 'init'

"$BUNDLE/install.sh" --dry-run "$CONSUMER" | grep -q '=== xq-sdlc install summary ==='
echo 'release package smoke test: ok'