#!/usr/bin/env python3
"""Local tests for xq-sdlc Claude Code hooks."""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HOOKS_DIR = Path(__file__).resolve().parent / "xq-sdlc"
STAGE_GATE = HOOKS_DIR / "pre_tool_use_stage_gate.py"
APPROVAL_FILES = HOOKS_DIR / "pre_tool_use_approval_lock_files.py"
APPROVAL_SHELL = HOOKS_DIR / "pre_tool_use_approval_lock_shell.py"
STOP_GATE = HOOKS_DIR / "stop_verify_gate.py"


def run_hook(script: Path, payload: dict, env: dict | None = None) -> subprocess.CompletedProcess:
    full_env = os.environ.copy()
    full_env.update(env or {})
    return subprocess.run(
        [sys.executable, str(script)],
        input=json.dumps(payload),
        text=True,
        capture_output=True,
        env=full_env,
        cwd=str(HOOKS_DIR),
    )


class HookTestBase(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.project = Path(self._tmp.name)
        (self.project / "intent" / "feat-a").mkdir(parents=True)
        (self.project / ".xq-sdlc").mkdir(parents=True)
        self.env = {"CLAUDE_PROJECT_DIR": str(self.project)}
        subprocess.run(
            ["git", "init"],
            cwd=self.project,
            capture_output=True,
            check=True,
        )
        subprocess.run(
            ["git", "config", "user.email", "hooks-test@example.com"],
            cwd=self.project,
            capture_output=True,
            check=True,
        )
        subprocess.run(
            ["git", "config", "user.name", "hooks-test"],
            cwd=self.project,
            capture_output=True,
            check=True,
        )
        subprocess.run(
            ["git", "commit", "--allow-empty", "-m", "init"],
            cwd=self.project,
            capture_output=True,
            check=True,
        )

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def write_spec(self, status: str) -> None:
        (self.project / "intent" / "feat-a" / "spec.md").write_text(
            f"---\nfeature: feat-a\nstage: design\nstatus: {status}\n---\n",
            encoding="utf-8",
        )

    def src_path(self) -> str:
        return str(self.project / "src" / "main.py")


class StageGateTests(HookTestBase):
    def test_blocks_code_when_spec_draft(self) -> None:
        self.write_spec("draft")
        os.makedirs(self.project / "src", exist_ok=True)
        r = run_hook(
            STAGE_GATE,
            {
                "tool_name": "Write",
                "tool_input": {"file_path": self.src_path(), "content": "x"},
                "cwd": str(self.project),
            },
            self.env,
        )
        self.assertEqual(r.returncode, 2)
        self.assertIn("stage gate", r.stderr)

    def test_allows_code_when_spec_approved(self) -> None:
        self.write_spec("approved")
        os.makedirs(self.project / "src", exist_ok=True)
        r = run_hook(
            STAGE_GATE,
            {
                "tool_name": "Write",
                "tool_input": {"file_path": self.src_path(), "content": "x"},
                "cwd": str(self.project),
            },
            self.env,
        )
        self.assertEqual(r.returncode, 0)

    def test_always_allows_intent_edits(self) -> None:
        self.write_spec("draft")
        intent_file = str(self.project / "intent" / "feat-a" / "spec.md")
        r = run_hook(
            STAGE_GATE,
            {
                "tool_name": "Edit",
                "tool_input": {
                    "file_path": intent_file,
                    "old_string": "draft",
                    "new_string": "in-review",
                },
            },
            self.env,
        )
        self.assertEqual(r.returncode, 0)

    def test_warns_when_feature_unknown(self) -> None:
        (self.project / "intent" / "feat-b").mkdir()
        os.makedirs(self.project / "src", exist_ok=True)
        r = run_hook(
            STAGE_GATE,
            {
                "tool_name": "Write",
                "tool_input": {"file_path": self.src_path(), "content": "x"},
                "cwd": str(self.project),
            },
            self.env,
        )
        self.assertEqual(r.returncode, 0)
        self.assertIn("could not determine", r.stderr)


class ApprovalLockFileTests(HookTestBase):
    def test_blocks_setting_approved(self) -> None:
        path = self.project / "intent" / "feat-a" / "spec.md"
        path.write_text(
            "---\nfeature: feat-a\nstatus: in-review\n---\n",
            encoding="utf-8",
        )
        r = run_hook(
            APPROVAL_FILES,
            {
                "tool_name": "Edit",
                "tool_input": {
                    "file_path": str(path),
                    "old_string": "in-review",
                    "new_string": "approved",
                },
            },
            self.env,
        )
        self.assertEqual(r.returncode, 2)
        self.assertIn("approval lock", r.stderr)

    def test_blocks_edit_approved_without_draft(self) -> None:
        path = self.project / "intent" / "feat-a" / "spec.md"
        path.write_text(
            "---\nfeature: feat-a\nstatus: approved\n---\nbody\n",
            encoding="utf-8",
        )
        r = run_hook(
            APPROVAL_FILES,
            {
                "tool_name": "Edit",
                "tool_input": {
                    "file_path": str(path),
                    "old_string": "body",
                    "new_string": "body2",
                },
            },
            self.env,
        )
        self.assertEqual(r.returncode, 2)

    def test_allows_edit_approved_with_draft_reset(self) -> None:
        path = self.project / "intent" / "feat-a" / "spec.md"
        path.write_text(
            "---\nfeature: feat-a\nstatus: approved\n---\n",
            encoding="utf-8",
        )
        r = run_hook(
            APPROVAL_FILES,
            {
                "tool_name": "Edit",
                "tool_input": {
                    "file_path": str(path),
                    "old_string": "approved",
                    "new_string": "draft",
                },
            },
            self.env,
        )
        self.assertEqual(r.returncode, 0)


class ApprovalShellTests(HookTestBase):
    def test_blocks_sed_approved_on_intent(self) -> None:
        path = self.project / "intent" / "feat-a" / "spec.md"
        path.write_text("---\nstatus: in-review\n---\n", encoding="utf-8")
        cmd = f"sed -i 's/in-review/approved/' {path}"
        r = run_hook(
            APPROVAL_SHELL,
            {"tool_name": "Bash", "tool_input": {"command": cmd}},
            self.env,
        )
        self.assertEqual(r.returncode, 2)


class StopGateTests(HookTestBase):
    def _tree_state(self) -> str:
        head = subprocess.run(
            ["git", "-C", str(self.project), "rev-parse", "HEAD"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        dirty = subprocess.run(
            ["git", "-C", str(self.project), "diff-index", "--quiet", "HEAD", "--"],
        ).returncode
        return f"{head}:{'dirty' if dirty else 'clean'}"

    def test_blocks_without_verify(self) -> None:
        r = run_hook(STOP_GATE, {"hook_event_name": "Stop"}, self.env)
        self.assertEqual(r.returncode, 2)
        self.assertIn("verify", r.stderr.lower())

    def test_allows_after_passing_verify(self) -> None:
        tree = self._tree_state()
        (self.project / ".xq-sdlc" / "last-verify.json").write_text(
            json.dumps(
                {
                    "passed": True,
                    "finished_at": "2026-12-31T00:00:00Z",
                    "tree_state": tree,
                    "commit": tree.split(":")[0],
                }
            ),
            encoding="utf-8",
        )
        r = run_hook(STOP_GATE, {"hook_event_name": "Stop"}, self.env)
        self.assertEqual(r.returncode, 0)

    def test_anti_loop_allows_after_repeated_blocks(self) -> None:
        tree = self._tree_state()
        state = {
            "consecutive_blocks": 3,
            "tree_at_streak_start": tree,
        }
        (self.project / ".xq-sdlc" / "stop-gate-state.json").write_text(
            json.dumps(state),
            encoding="utf-8",
        )
        r = run_hook(STOP_GATE, {"hook_event_name": "Stop"}, self.env)
        self.assertEqual(r.returncode, 0)
        self.assertIn("allowing stop", r.stderr.lower())


if __name__ == "__main__":
    unittest.main(verbosity=2)