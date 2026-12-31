#!/bin/sh
# POSIX sh: may run as `bash update.sh` or `curl ... | sh -s -- ...`.
set -eu
(set -o pipefail 2>/dev/null) || true

VERSION=""
TARGET=""
REPO="ExperienceQuality/xq-sdlc"
DRY_RUN=0
ASSUME_YES=false
LOCAL_ARCHIVE=""
LOCAL_CHECKSUM=""

usage() {
  cat <<'EOF'
Usage: update.sh --target PATH --version vX.Y.Z [OPTIONS]

Upgrade xq-sdlc in a consumer git repository (re-applies framework-owned files).

Options:
  --target PATH       Repository root (required).
  --version vX.Y.Z    Release tag (required).
  --repo OWNER/REPO   GitHub repo with releases (default: ExperienceQuality/xq-sdlc).
  --archive PATH      Local tarball (requires --checksum).
  --checksum PATH     Local SHA-256 file for --archive.
  --dry-run           Print update summary; write nothing.
  --yes               Proceed when uncommitted changes overlap xq-sdlc paths.
  --help              Show this help.

Prerequisites: git, bash, curl, tar, jq, and a SHA-256 tool (shasum, sha256sum, or openssl).
EOF
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --target) TARGET="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    --repo) REPO="$2"; shift 2 ;;
    --archive) LOCAL_ARCHIVE="$2"; shift 2 ;;
    --checksum) LOCAL_CHECKSUM="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --yes) ASSUME_YES=true; shift ;;
    -h|--help) usage ;;
    *) echo "xq-sdlc update: unknown option: $1" >&2; usage ;;
  esac
done

error() {
  echo "xq-sdlc update: $1" >&2
  exit 1
}

if [ -z "$TARGET" ] || [ -z "$VERSION" ]; then
  error '--target and --version are required'
fi

if ! echo "$VERSION" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+'; then
  error "version must match vX.Y.Z, got $VERSION"
fi

TARGET="$(cd "$TARGET" && pwd)"
ARCHIVE_NAME="xq-sdlc-${VERSION}.tar.gz"
CHECKSUM_NAME="${ARCHIVE_NAME}.sha256"

for cmd in git curl tar bash jq; do
  command -v "$cmd" >/dev/null 2>&1 || error "required command not found: $cmd"
done

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}';
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | awk '{print $1}';
  elif command -v openssl >/dev/null 2>&1; then openssl dgst -sha256 "$1" | awk '{print $NF}';
  else error 'no SHA-256 tool found (need sha256sum, shasum, or openssl)'; fi
}

[ -d "$TARGET" ] || error "target directory does not exist: $TARGET"
[ -d "$TARGET/.git" ] || error "target is not a git repository: $TARGET"

GIT_TOP="$(git -C "$TARGET" rev-parse --show-toplevel 2>/dev/null)" || error 'git rev-parse failed'
[ "$GIT_TOP" = "$TARGET" ] || error "target must be the git repository root; use: $GIT_TOP"

MANIFEST="$TARGET/.xq-sdlc/manifest"
VERSION_FILE="$TARGET/.xq-sdlc/VERSION"
[ -f "$MANIFEST" ] || error 'no existing xq-sdlc installation; use install.sh'

CURRENT_TAG=""
if [ -f "$VERSION_FILE" ]; then
  CURRENT_TAG="$(grep -E '^tag: ' "$VERSION_FILE" 2>/dev/null | sed 's/^tag: //' | head -1)"
fi

if [ -n "$CURRENT_TAG" ] && [ "$CURRENT_TAG" = "$VERSION" ]; then
  echo "Already at $VERSION. No update needed."
  exit 0
fi

DIRTY_PATHS="$(git -C "$TARGET" status --porcelain --untracked-files=no 2>/dev/null | sed -e 's/^...//' -e 's/.* -> //' -e 's/^"//' -e 's/"$//' || true)"
if [ -n "$DIRTY_PATHS" ]; then
  OVERLAP="$(printf '%s\n' "$DIRTY_PATHS" | grep -E '^(\.xq-sdlc/|\.claude/hooks/xq-sdlc/|\.claude/xq-sdlc/|\.claude/settings\.json|\.claude/skills/)' || true)"
  if [ -z "$OVERLAP" ]; then
    echo 'Note: uncommitted changes exist outside xq-sdlc-managed paths; proceeding.'
  else
    echo 'Warning: uncommitted changes overlap xq-sdlc-managed paths:' >&2
    printf '%s\n' "$OVERLAP" | sed 's/^/  /' >&2
    if [ "$ASSUME_YES" = true ]; then
      :
    elif [ -t 0 ]; then
      printf '%s' 'Continue? [y/N] '
      read -r confirm || true
      case "$confirm" in y|Y) ;; *) error 'update cancelled'; esac
    else
      error 'uncommitted changes overlap xq-sdlc paths; commit them or pass --yes'
    fi
  fi
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if [ -n "$LOCAL_ARCHIVE" ] && [ -n "$LOCAL_CHECKSUM" ]; then
  cp "$LOCAL_ARCHIVE" "$TMP_DIR/$ARCHIVE_NAME"
  cp "$LOCAL_CHECKSUM" "$TMP_DIR/$CHECKSUM_NAME"
elif [ -n "$LOCAL_ARCHIVE" ] || [ -n "$LOCAL_CHECKSUM" ]; then
  error '--archive and --checksum must be used together'
else
  RELEASE_URL="https://github.com/${REPO}/releases/download/${VERSION}/${ARCHIVE_NAME}"
  CHECKSUM_URL="https://github.com/${REPO}/releases/download/${VERSION}/${CHECKSUM_NAME}"
  echo "Downloading ${ARCHIVE_NAME}..."
  curl -fsSL "$RELEASE_URL" -o "$TMP_DIR/$ARCHIVE_NAME" || error "failed to download $RELEASE_URL"
  curl -fsSL "$CHECKSUM_URL" -o "$TMP_DIR/$CHECKSUM_NAME" || error "failed to download $CHECKSUM_URL"
fi

EXPECTED="$(awk '{print $1}' "$TMP_DIR/$CHECKSUM_NAME" | tr -d ' \n')"
ACTUAL="$(sha256_file "$TMP_DIR/$ARCHIVE_NAME")"
[ "$EXPECTED" = "$ACTUAL" ] || error "checksum mismatch: expected $EXPECTED, got $ACTUAL"

EXTRACT_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR" "$EXTRACT_DIR"' EXIT
tar -xzf "$TMP_DIR/$ARCHIVE_NAME" -C "$EXTRACT_DIR"

if [ -d "$EXTRACT_DIR/xq-sdlc-${VERSION}" ]; then
  FRAMEWORK_ROOT="$EXTRACT_DIR/xq-sdlc-${VERSION}"
elif [ -f "$EXTRACT_DIR/VERSION" ] && [ -d "$EXTRACT_DIR/skills" ]; then
  FRAMEWORK_ROOT="$EXTRACT_DIR"
else
  error 'could not locate framework root inside archive'
fi

[ -f "$FRAMEWORK_ROOT/scripts/framework-apply.sh" ] || error 'archive missing scripts/framework-apply.sh'

export XQ_FRAMEWORK_ROOT="$FRAMEWORK_ROOT"
export XQ_TARGET_ROOT="$TARGET"
export XQ_DRY_RUN="$DRY_RUN"
export XQ_FORCE_FIRST_INSTALL=0
export XQ_SUMMARY_TITLE='=== xq-sdlc update summary ==='

bash "$FRAMEWORK_ROOT/scripts/framework-apply.sh"
echo "xq-sdlc updated to $VERSION in $TARGET"