# xq-sdlc hooks (source)

Claude Code hook scripts for the v1 **stage gate** ([#20](https://github.com/ExperienceQuality/xq-sdlc/issues/20), [#21](https://github.com/ExperienceQuality/xq-sdlc/issues/21)) and **approval lock** ([#24](https://github.com/ExperienceQuality/xq-sdlc/issues/24)).

## Install

`install.sh` copies scripts to `.claude/hooks/xq-sdlc/` in the consumer repo and merges `hooks/hooks.json` into `.claude/settings.json` (xq-sdlc entries only). Commands use `${CLAUDE_PROJECT_DIR}/.claude/hooks/xq-sdlc/...` so they resolve from the project root.

**Prerequisites:** `python3` (3.9+) on the machine running Claude Code; `jq` is required for install only.

**Local state (gitignored):**

| File | Written by |
|------|------------|
| `.xq-sdlc/last-verify.json` | **verify** skill after a run |
| `.xq-sdlc/stop-gate-state.json` | Stop hook (anti-loop) |

`install.sh` appends these paths to `.gitignore` when missing.

## Hooks

| Script | Event | Matcher | Issue |
|--------|-------|---------|-------|
| `pre_tool_use_stage_gate.py` | `PreToolUse` | `Write\|Edit` | #20 |
| `pre_tool_use_approval_lock_files.py` | `PreToolUse` | `Write\|Edit` | #24 |
| `pre_tool_use_approval_lock_shell.py` | `PreToolUse`, `PreSkillShellCommand` | `Bash\|PowerShell` | #24 (best effort) |
| `stop_verify_gate.py` | `Stop` | *(none)* | #21 |

Denials use **exit code 2** and a message on stderr (Claude Code `PreToolUse` / `Stop` behavior).

### Stage gate (#20)

- Blocks `Write` / `Edit` to code and test paths outside `intent/` when the active feature’s `spec.md` is not `status: approved`.
- Always allows edits under `intent/` (approval lock handles those files).
- Resolves the feature from the path (`/intent/<slug>/`) or, if unknown, uses the sole `intent/` subfolder; otherwise **allows and warns**.

### Verify gate (#21)

- **verify** records pass/fail and working-tree state in `.xq-sdlc/last-verify.json`.
- `Stop` blocks when there is no passing verify for the current tree, or the last run failed.
- After **3** consecutive blocks with no tree change, allows stop (anti-loop).

### Approval lock (#24)

- Blocks Claude from setting `status: approved` on stage files under `intent/<feature>/`.
- Blocks edits to an already **approved** artifact unless the same edit sets `status: draft`.
- Shell and `gh` checks are **best effort** (see issue #24); skills must never approve parent issue intent or shared spec comment.

## Tests

From the framework repo root:

```bash
python3 hooks/test_hooks.py
```

## Reference

- Artifact and approval rules: [docs/artifacts.md](../docs/artifacts.md)
- Claude Code hooks: [Hooks reference](https://code.claude.com/docs/en/hooks)