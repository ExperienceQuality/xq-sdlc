#!/usr/bin/env bash
# Build release assets: tarball, checksum, standalone install.sh and update.sh.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: package-release.sh --version vX.Y.Z

Creates dist/:
  install.sh
  update.sh
  xq-sdlc-<VERSION>.tar.gz
  xq-sdlc-<VERSION>.tar.gz.sha256

The tarball contains skills/, hooks/, templates/, docs/artifacts.md, VERSION,
and scripts/framework-apply.sh (no standalone install.sh inside the bundle).
EOF
  exit 2
}

error() {
  printf 'package-release.sh: %s\n' "$1" >&2
  exit 1
}

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

VERSION=""
while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    -h|--help) usage ;;
    *)
      if [ -z "$VERSION" ]; then
        VERSION="$1"
        shift
      else
        error "unexpected argument: $1"
      fi
      ;;
  esac
done

[ -n "$VERSION" ] || error '--version is required (e.g. v1.0.1)'

if ! echo "$VERSION" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$'; then
  error "version must match vX.Y.Z, got $VERSION"
fi

command -v git >/dev/null 2>&1 || error 'git is required'
for path in install.sh update.sh scripts/framework-apply.sh skills hooks templates docs/artifacts.md; do
  [ -e "$REPO_ROOT/$path" ] || error "missing required path: $path"
done

COMMIT="$(git rev-parse HEAD 2>/dev/null)" || error 'not a git repository'

STAGING="$(mktemp -d "${TMPDIR:-/tmp}/xq-sdlc-pkg.XXXXXX")"
cleanup() { rm -rf "$STAGING"; }
trap cleanup EXIT

PKG_NAME="xq-sdlc-${VERSION}"
PKG_DIR="$STAGING/$PKG_NAME"
mkdir -p "$PKG_DIR/docs" "$PKG_DIR/scripts"

cp "$REPO_ROOT/scripts/framework-apply.sh" "$PKG_DIR/scripts/"
chmod +x "$PKG_DIR/scripts/framework-apply.sh"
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
CHECKSUM="$DIST/${PKG_NAME}.tar.gz.sha256"

(
  cd "$STAGING"
  tar czf "$TARBALL" "$PKG_NAME"
)

if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$TARBALL" | awk '{print $1}' >"$CHECKSUM"
elif command -v shasum >/dev/null 2>&1; then
  shasum -a 256 "$TARBALL" | awk '{print $1}' >"$CHECKSUM"
else
  openssl dgst -sha256 "$TARBALL" | awk '{print $NF}' >"$CHECKSUM"
fi

if command -v sha256sum >/dev/null 2>&1; then
  ACTUAL="$(sha256sum "$TARBALL" | awk '{print $1}')"
elif command -v shasum >/dev/null 2>&1; then
  ACTUAL="$(shasum -a 256 "$TARBALL" | awk '{print $1}')"
else
  ACTUAL="$(openssl dgst -sha256 "$TARBALL" | awk '{print $NF}')"
fi
[ "$(cat "$CHECKSUM")" = "$ACTUAL" ] || error 'checksum self-check failed'

cp "$REPO_ROOT/install.sh" "$REPO_ROOT/update.sh" "$DIST/"
chmod +x "$DIST/install.sh" "$DIST/update.sh"

printf 'Wrote %s\n' "$DIST/install.sh"
printf 'Wrote %s\n' "$DIST/update.sh"
printf 'Wrote %s\n' "$TARBALL"
printf 'Wrote %s\n' "$CHECKSUM"