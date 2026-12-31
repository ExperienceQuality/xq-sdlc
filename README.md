# xq-sdlc

Stage-gated SDLC framework for Experience Quality repos. Agents and skills move work through **intent → spec → plan → build**, with human approval on stage artifacts before downstream steps run.

Canonical artifact formats, approval rules, and paths: [docs/artifacts.md](docs/artifacts.md).

## v1 scope

- Vendored install via `install.sh` into a consumer repo’s `.claude/` (no marketplace, no plugin manifest).
- Stage skills (vendored under `.claude/skills/`): **setup**, **intent**, **spec**, **spec-check**, **plan**, **build**, **verify**.
- Hooks: stage gate and approval lock (registered when shipped in this repo).
- Templates for `CLAUDE.md` and stage markdown files.

**Non-goals for v1:** Cursor-specific packaging, automatic multi-repo updates, Windows installer, uninstaller.

## Install and update

### From a GitHub release (recommended)

1. Open [Releases](https://github.com/ExperienceQuality/xq-sdlc/releases) and download `xq-sdlc-<version>.tar.gz` or `.zip` for the version you want.
2. Extract (top-level folder is `xq-sdlc-<version>/` with `install.sh` at its root):

   ```sh
   tar xzf xq-sdlc-v1.0.1.tar.gz
   ```

3. Run the installer against your consumer repo (must be the root of a git repository):

   ```sh
   ./xq-sdlc-v1.0.1/install.sh /path/to/consumer-repo
   ```

Preview changes without writing files:

```sh
./xq-sdlc-v1.0.1/install.sh /path/to/consumer-repo --dry-run
```

Install into the current directory:

```sh
cd /path/to/consumer-repo
/path/to/xq-sdlc-v1.0.1/install.sh
```

**Update:** download the newer release asset, extract, and re-run `install.sh` for each consumer repo. Framework-owned files are refreshed; repo-specific files (see below) are preserved.

### From a git clone (development)

```sh
/path/to/xq-sdlc/install.sh /path/to/consumer-repo
```

Same options as above (`--dry-run`, default target = current directory). The clone must be a git checkout so `install.sh` can record version metadata; release tarballs ship a bundled `VERSION` file instead.

### Building release archives locally

Maintainers with a git checkout:

```sh
./scripts/package-release.sh v1.0.1   # or omit VERSION to use git describe
ls dist/
```

Smoke test packaging and a dry-run install from the tarball:

```sh
./scripts/test-release-package.sh
```

**After install:** run the **setup** skill in Claude Code (`/setup`) to fill in build, test, and lint commands in `.xq-sdlc/config.yml` and to add or extend `CLAUDE.md`.

**Prerequisites:** `bash`, `git`, and `jq` (for merging hook entries into `.claude/settings.json`).

Installed version is recorded in `.xq-sdlc/VERSION` in the consumer repo.

## Source layout → consumer paths

Framework source lives at the **root** of the xq-sdlc repository. `install.sh` copies into the consumer repo as follows:

| xq-sdlc source | Consumer destination | Notes |
| --- | --- | --- |
| `skills/<name>/` | `.claude/skills/<name>/` | Framework-owned; refreshed on update |
| `hooks/*` (except `hooks.json`) | `.claude/hooks/xq-sdlc/` | Hook scripts; executable bit preserved |
| `hooks/hooks.json` | merged into `.claude/settings.json` | xq-sdlc hook entries only; other settings preserved |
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