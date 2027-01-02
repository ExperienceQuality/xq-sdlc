# xq-sdlc hooks (source)

Claude Code hook scripts for the v1 **stage gate** ([#20](https://github.com/ExperienceQuality/xq-sdlc/issues/20), [#21](https://github.com/ExperienceQuality/xq-sdlc/issues/21)) and **approval lock** ([#24](https://github.com/ExperienceQuality/xq-sdlc/issues/24)).

## Install

`install.sh` copies scripts to `.claude/hooks/xq-sdlc/` in the consumer repo and merges `hooks/hooks.json` into `.claude/settings.json` (xq-sdlc entries only). Commands use `${CLAUDE_PROJECT_DIR}/.claude/hooks/xq-sdlc/...` so they resolve from the project root.

**Prerequisites:** `python3` (3.9+) on the machine running Claude Code; `jq` is required for install only.

**Local state (gitignored):**

| File | Written by |
|------|------------|
| `.xq-sdlc/last-verify.json` | `record_verify.py`, run by the **verify** skill |
| `.xq-sdlc/stop-gate-state.json` | SessionStart hook (baselines) and Stop hook (anti-loop) |
| `.xq-sdlc/active-feature` | **intent**, **spec**, **plan**, and **build** skills: the slug being worked on |

`install.sh` appends these paths to `.gitignore` when missing.

## Hooks

| Script | Event | Matcher | Issue |
|--------|-------|---------|-------|
| `session_start_baseline.py` | `SessionStart` | *(none)* | #21 |
| `pre_tool_use_stage_gate.py` | `PreToolUse` | `Write\|Edit`, `Bash\|PowerShell` (best effort) | #20 |
| `pre_tool_use_approval_lock_files.py` | `PreToolUse` | `Write\|Edit` | #24 |
| `pre_tool_use_approval_lock_shell.py` | `PreToolUse`, `PreSkillShellCommand` | `Bash\|PowerShell` | #24 (best effort) |
| `stop_verify_gate.py` | `Stop` | *(none)* | #21 |

Denials use **exit code 2** and a message on stderr (Claude Code `PreToolUse` / `Stop` behavior).

### Stage gate (#20)

- Blocks `Write` / `Edit` to code and test paths outside `intent/` when the active feature’s `spec.md` is not `status: approved`.
- Always allows edits under `intent/` (approval lock handles those files).
- Uses the feature named in `.xq-sdlc/active-feature`, else the sole `intent/` subfolder; otherwise **allows and warns** both Claude and the person.
- Shell commands are **best effort**: redirects, `tee`, `sed -i`, `perl -i`, `cp`, and `mv` into code paths are blocked. Inline scripts, `git apply`, and native PowerShell cmdlets are not detected.

### Verify gate (#21)

- `record_verify.py` stores pass/fail and a hash of the code: every tracked or new file except ignored files, `.claude/settings.local.json`, generated Xcode files (`*.xcodeproj/*`, the tracked `Package.resolved`), `intent/`, `.xq-sdlc/`, `docs/`, and Markdown outside code folders. Committing the same code keeps the record valid. Uncommitted edits inside a submodule are not seen.
- `SessionStart` stores the same hash, so a session that changes no code can stop freely. Every new session, including one from `/clear`, starts from the code as it is; resuming keeps the original baseline. If `SessionStart` did not run, the first `Stop` records the baseline instead of blocking.
- `Stop` blocks when the code changed and has no passing verify, or when verify failed in this session.
- After **3** consecutive blocks with no tree change, allows stop (anti-loop).

### Approval lock (#24)

- Blocks Claude from setting `status: approved` on stage files under `intent/<feature>/`.
- Blocks edits to an already **approved** artifact unless the same edit sets `status: draft`. Adding or ticking step checkboxes in `plan.md` is allowed.
- Shell and `gh` checks are **best effort** (see issue #24); skills must never approve parent issue intent or shared spec comment.

## Tests

From the framework repo root:

```bash
python3 hooks/test_hooks.py
```

## Reference

- Artifact and approval rules: [docs/artifacts.md](../docs/artifacts.md)
- Claude Code hooks: [Hooks reference](https://code.claude.com/docs/en/hooks)