#!/usr/bin/env bash
# Build xq-sdlc release archives (tar.gz + zip) for distribution without git clone.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: package-release.sh [VERSION]

Create dist/xq-sdlc-<VERSION>.tar.gz and .zip containing install.sh and the
framework tree install.sh needs (plus docs/artifacts.md and bundled VERSION).

  VERSION   Release label (e.g. v1.0.1). Defaults to git describe or HEAD.

Run from a git checkout so commit SHA can be recorded in VERSION.
EOF
}

error() {
  printf 'package-release.sh: %s\n' "$1" >&2
  exit 1
}

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

command -v git >/dev/null 2>&1 || error 'git is required'
[ -f "$REPO_ROOT/install.sh" ] || error "missing install.sh at repo root"

VERSION="${1:-}"
if [ -z "$VERSION" ]; then
  VERSION="$(git describe --tags --always --dirty 2>/dev/null || true)"
  [ -n "$VERSION" ] || error 'could not determine VERSION; pass it as an argument'
fi

COMMIT="$(git rev-parse HEAD 2>/dev/null)" || error 'not a git repository'

for path in skills hooks templates docs/artifacts.md; do
  [ -e "$REPO_ROOT/$path" ] || error "missing required path: $path"
done

STAGING="$(mktemp -d "${TMPDIR:-/tmp}/xq-sdlc-pkg.XXXXXX")"
cleanup() { rm -rf "$STAGING"; }
trap cleanup EXIT

PKG_NAME="xq-sdlc-${VERSION}"
PKG_DIR="$STAGING/$PKG_NAME"
mkdir -p "$PKG_DIR/docs"

cp "$REPO_ROOT/install.sh" "$PKG_DIR/"
chmod +x "$PKG_DIR/install.sh"
cp -R "$REPO_ROOT/skills" "$REPO_ROOT/hooks" "$REPO_ROOT/templates" "$PKG_DIR/"
cp "$REPO_ROOT/docs/artifacts.md" "$PKG_DIR/docs/"

DIRTY_LINE=''
if ! git diff --quiet HEAD -- 2>/dev/null \
  || ! git diff --cached --quiet HEAD -- 2>/dev/null; then
  DIRTY_LINE='dirty: true'
fi

{
  printf 'tag: %s\n' "$VERSION"
  printf 'commit: %s\n' "$COMMIT"
  [ -n "$DIRTY_LINE" ] && printf '%s\n' "$DIRTY_LINE"
} >"$PKG_DIR/VERSION"

DIST="$REPO_ROOT/dist"
mkdir -p "$DIST"

TARBALL="$DIST/${PKG_NAME}.tar.gz"
ZIPFILE="$DIST/${PKG_NAME}.zip"

(
  cd "$STAGING"
  tar czf "$TARBALL" "$PKG_NAME"
  if command -v zip >/dev/null 2>&1; then
    zip -rq "$ZIPFILE" "$PKG_NAME"
  else
    error 'zip is required to build the .zip release asset'
  fi
)

printf 'Wrote %s\n' "$TARBALL"
printf 'Wrote %s\n' "$ZIPFILE"