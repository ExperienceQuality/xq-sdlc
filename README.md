# xq-sdlc

Stage-gated SDLC framework for Experience Quality repos. Agents and skills move work through **intent → spec → plan → build**, with human approval on stage artifacts before downstream steps run.

Canonical artifact formats, approval rules, and paths: [docs/artifacts.md](docs/artifacts.md).

## v1 scope

- Vendored install via `install.sh` into a consumer repo’s `.claude/` (no marketplace, no plugin manifest).
- Stage skills (vendored under `.claude/skills/`): **setup**, **intent**, **spec**, **spec-check**, **plan**, **build**, **verify**. After the PR merges, **finish** removes the feature worktree, checks out main, pulls, and deletes the local feature branch.
- Hooks: stage gate and approval lock (registered when shipped in this repo).
- Templates for `CLAUDE.md` and stage markdown files.

**Non-goals for v1:** Cursor-specific packaging, automatic multi-repo updates, Windows installer, uninstaller.

## Requirements

| Activity | Requirements |
| --- | --- |
| Install (`install.sh`) | POSIX `sh`, `bash`, `git`, `curl`, `tar`, `jq`, `python3` 3.9+ (hooks), and a SHA-256 tool (`sha256sum`, `shasum`, or `openssl`). Target must be a git repo **without** an existing `.xq-sdlc/` install. |
| Upgrade (`update.sh`) | Same as install. Target must already have `.xq-sdlc/manifest` from a prior install. |

## Install

From the **consumer repository root**. The first line looks up the latest release; to pin one, set `XQ_VERSION` to a tag from [Releases](https://github.com/ExperienceQuality/xq-sdlc/releases) instead (v1.0.2 or later).

```sh
XQ_VERSION="$(basename "$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/ExperienceQuality/xq-sdlc/releases/latest)")"
curl -LsSf "https://github.com/ExperienceQuality/xq-sdlc/releases/download/$XQ_VERSION/install.sh" | sh -s -- --target . --version "$XQ_VERSION"
```

Non-interactive when xq-sdlc-managed paths are dirty (CI or piped stdin) — add `--yes`:

```sh
XQ_VERSION="$(basename "$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/ExperienceQuality/xq-sdlc/releases/latest)")"
curl -LsSf "https://github.com/ExperienceQuality/xq-sdlc/releases/download/$XQ_VERSION/install.sh" | sh -s -- --target . --version "$XQ_VERSION" --yes
```

Local archive (after building or downloading `xq-sdlc-vX.Y.Z.tar.gz` and its `.sha256`):

```sh
bash install.sh --target . --version vX.Y.Z --archive xq-sdlc-vX.Y.Z.tar.gz --checksum xq-sdlc-vX.Y.Z.tar.gz.sha256
```

`install.sh` refuses to run when `.xq-sdlc/manifest` already exists — use `update.sh` to upgrade.

### `install.sh` flags

| Flag | Meaning |
| --- | --- |
| `--target PATH` | Repository root (required). |
| `--version vX.Y.Z` | Release tag (required). |
| `--repo OWNER/REPO` | Default `ExperienceQuality/xq-sdlc`. |
| `--archive` / `--checksum` | Local tarball + checksum instead of download. |
| `--dry-run` | Preflight + summary only; write nothing. |
| `--yes` | Proceed when uncommitted changes overlap xq-sdlc-managed paths. |
| `--help` | Usage. |

## Upgrade

```sh
XQ_VERSION="$(basename "$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/ExperienceQuality/xq-sdlc/releases/latest)")"
curl -LsSf "https://github.com/ExperienceQuality/xq-sdlc/releases/download/$XQ_VERSION/update.sh" | sh -s -- --target . --version "$XQ_VERSION"
```

`update.sh` downloads the same release bundle as `install.sh`, verifies SHA-256, and re-applies framework-owned files. It exits immediately when the consumer is already at `--version`. Preserved paths are unchanged (see below).

## After install

Run the **setup** skill in Claude Code (`/setup`) to fill in build, test, and lint commands in `.xq-sdlc/config.yml` and to add or extend `CLAUDE.md`.

Installed version is recorded in `.xq-sdlc/VERSION` in the consumer repo.

### Building release assets locally

Maintainers (git checkout):

```sh
./scripts/package-release.sh --version v1.0.1
./scripts/test-release-package.sh
ls dist/
```

Produces `install.sh`, `update.sh`, `xq-sdlc-<version>.tar.gz`, and checksum file for upload to [GitHub Releases](https://github.com/ExperienceQuality/xq-sdlc/releases).

## Source layout → consumer paths

Framework source lives at the **root** of the xq-sdlc repository. `install.sh` copies into the consumer repo as follows:

| xq-sdlc source | Consumer destination | Notes |
| --- | --- | --- |
| `skills/<name>/` | `.claude/skills/<name>/` | Framework-owned; refreshed on update |
| `hooks/*` (except `hooks.json`) | `.claude/hooks/xq-sdlc/` | Hook scripts; executable bit preserved |
| `hooks/hooks.json` | merged into `.claude/settings.json` | xq-sdlc hook entries only; other settings preserved |
| `docs/artifacts.md` | `.claude/xq-sdlc/docs/artifacts.md` | Artifact and approval rules the skills link to |
| `templates/` | `.claude/xq-sdlc/templates/` | Includes starter `CLAUDE.md` template |
| — | `intent/` | Created empty if missing |
| `templates/config.yml` | `.xq-sdlc/config.yml` | Created only if missing (setup skill fills commands) |

**Preserved on update (never overwritten by install):** `.xq-sdlc/config.yml` (once present), `intent/` contents, repo root `CLAUDE.md`, `.claude/settings.local.json`, and any skills or hooks not installed by xq-sdlc.

Hook commands use `$CLAUDE_PROJECT_DIR` so they work regardless of the shell’s current working directory. See [Claude Code project settings](https://code.claude.com/docs/en/claude-directory) for how `.claude/settings.json` and `.claude/skills/` are loaded.

## Repo artifacts (consumer)

Per-feature files live under `intent/<feature-slug>/` (`intent.md`, `spec.md`, `plan.md`, `summary.md`). Repo settings live in `.xq-sdlc/config.yml`. Details: [docs/artifacts.md](docs/artifacts.md).

### `.xq-sdlc/config.yml`

Written by `install.sh` (empty commands) and completed by the **setup** skill:

```yaml
commands:
  build: <shell command>
  test: <shell command>
  lint: <shell command>
parent_repo: ExperienceQuality/.github
```

`commands` are used by verify and the stage gate. `parent_repo` is the GitHub repository for cross-repo parent issues.

### Cross-repo features (brief)

When a feature spans repos, **intent** creates a parent issue in `parent_repo` (intent on the body; summary in a `<!-- xq-sdlc:summary -->` comment). **spec** drafts the shared spec comment (`<!-- xq-sdlc:spec -->`) after parent intent is approved, then per-repo **sub-spec** files (`intent/<slug>/spec.md` with `parent:`) after the shared spec is approved. **spec-check** compares sub-specs to the approved shared spec and reports gaps, overlaps, and mismatches on the parent issue. Each repo still runs **plan** → **build** → **verify** locally. Details: [docs/artifacts.md](docs/artifacts.md).