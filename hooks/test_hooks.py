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
SESSION_START = HOOKS_DIR / "session_start_baseline.py"
RECORD_VERIFY = HOOKS_DIR / "record_verify.py"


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
        out = json.loads(r.stdout)
        self.assertIn("could not determine", out["systemMessage"])
        self.assertIn("could not determine", out["hookSpecificOutput"]["additionalContext"])

    def write_src(self) -> subprocess.CompletedProcess:
        return run_hook(
            STAGE_GATE,
            {"tool_name": "Write", "tool_input": {"file_path": self.src_path(), "content": "x"}},
            self.env,
        )

    def test_active_feature_selects_spec_among_several(self) -> None:
        self.write_spec("draft")
        other = self.project / "intent" / "feat-b"
        other.mkdir()
        (other / "spec.md").write_text("---\nstatus: approved\n---\n", encoding="utf-8")
        active = self.project / ".xq-sdlc" / "active-feature"
        active.write_text("feat-a\n", encoding="utf-8")
        self.assertEqual(self.write_src().returncode, 2)
        active.write_text("feat-b\n", encoding="utf-8")
        self.assertEqual(self.write_src().returncode, 0)

    def test_nested_intent_folder_is_still_code(self) -> None:
        self.write_spec("draft")
        path = str(self.project / "src" / "intent" / "x" / "a.py")
        r = run_hook(
            STAGE_GATE,
            {"tool_name": "Write", "tool_input": {"file_path": path, "content": "x"}},
            self.env,
        )
        self.assertEqual(r.returncode, 2)

    def run_shell(self, command: str) -> int:
        payload = {
            "tool_name": "Bash",
            "tool_input": {"command": command},
            "cwd": str(self.project),
        }
        return run_hook(STAGE_GATE, payload, self.env).returncode

    def test_shell_writes_to_code_need_approved_spec(self) -> None:
        writes = [
            "echo hi > src/m.py",
            "echo hi >>src/m.py",
            "cat <<'EOF' > src/m.py\nit's > fine\nEOF",
            "printf x | tee -a src/m.py",
            "sed -i 's/a/b/' src/m.py",
            "sed -i '' 's/a/b/' src/m.py",
            "cd src && cp /tmp/x m.py",
            "ls\nmv a.py src/",
        ]
        self.write_spec("draft")
        for command in writes:
            with self.subTest(command):
                self.assertEqual(self.run_shell(command), 2)
        self.write_spec("approved")
        for command in writes:
            with self.subTest(command):
                self.assertEqual(self.run_shell(command), 0)

    def test_shell_reads_and_logs_are_allowed(self) -> None:
        self.write_spec("draft")
        for command in [
            "grep '>' src/m.py",
            "python3 src/m.py 2>&1 | tail -5",
            "npm test > test.log 2>/dev/null",
            "sed -n 1,5p src/m.py",
            "sed -i 's/src/lib/' intent/feat-a/spec.md",
            "cat src/m.py > /tmp/copy.py",
            "echo 'unbalanced",
        ]:
            with self.subTest(command):
                self.assertEqual(self.run_shell(command), 0)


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


class ApprovedPlanTests(HookTestBase):
    PLAN = "---\nstatus: approved\n---\n1. [ ] first\n2. second\n"

    def write(self, name: str, content: str) -> int:
        path = self.project / "intent" / "feat-a" / name
        path.write_text(self.PLAN, encoding="utf-8")
        payload = {"tool_name": "Write", "tool_input": {"file_path": str(path), "content": content}}
        return run_hook(APPROVAL_FILES, payload, self.env).returncode

    def test_allows_ticking_steps(self) -> None:
        self.assertEqual(self.write("plan.md", self.PLAN.replace("[ ]", "[x]")), 0)
        self.assertEqual(self.write("plan.md", self.PLAN.replace("2. ", "2. [x] ")), 0)

    def test_blocks_other_changes_while_ticking(self) -> None:
        ticked = self.PLAN.replace("[ ] first", "[x] something else")
        self.assertEqual(self.write("plan.md", ticked), 2)

    def test_exception_is_only_for_plan(self) -> None:
        self.assertEqual(self.write("spec.md", self.PLAN.replace("[ ]", "[x]")), 2)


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
    def setUp(self) -> None:
        super().setUp()
        (self.project / ".gitignore").write_text(".xq-sdlc/\n*.log\n", encoding="utf-8")
        self.code = self.project / "src" / "main.py"
        self.code.parent.mkdir()
        self.code.write_text("x = 1\n", encoding="utf-8")
        self.commit()

    def commit(self) -> None:
        for args in (["add", "-A"], ["commit", "-qm", "change"]):
            subprocess.run(["git", *args], cwd=self.project, capture_output=True, check=True)

    def start(self, session: str = "s1", source: str = "startup") -> None:
        r = run_hook(SESSION_START, {"session_id": session, "source": source}, self.env)
        self.assertEqual(r.returncode, 0, r.stderr)

    def verify(self, test: str = "pass") -> None:
        r = subprocess.run(
            [sys.executable, str(RECORD_VERIFY)]
            + ["--build", "skipped", "--lint", "pass", "--test", test, "--rounds", "1"],
            capture_output=True,
            text=True,
            env={**os.environ, **self.env},
        )
        self.assertEqual(r.returncode, 0, r.stderr)

    def stop(self, session: str = "s1") -> int:
        payload = {"hook_event_name": "Stop", "session_id": session}
        return run_hook(STOP_GATE, payload, self.env).returncode

    def test_blocks_without_verify(self) -> None:
        r = run_hook(STOP_GATE, {"hook_event_name": "Stop"}, self.env)
        self.assertEqual(r.returncode, 2)
        self.assertIn("verify", r.stderr.lower())

    def test_allows_after_passing_verify(self) -> None:
        self.start()
        self.verify()
        self.assertEqual(self.stop(), 0)

    def test_blocks_edit_to_already_dirty_file_after_verify(self) -> None:
        self.start()
        self.code.write_text("x = 2\n", encoding="utf-8")
        self.verify()
        self.code.write_text("x = (\n", encoding="utf-8")
        self.assertEqual(self.stop(), 2)

    def test_blocks_new_untracked_file_after_verify(self) -> None:
        self.start()
        self.verify()
        (self.project / "src" / "new.py").write_text("bad(\n", encoding="utf-8")
        self.assertEqual(self.stop(), 2)

    def test_commit_docs_intent_and_ignored_files_keep_verify_valid(self) -> None:
        self.start()
        self.code.write_text("x = 2\n", encoding="utf-8")
        (self.project / "src" / "new.py").write_text("y = 1\n", encoding="utf-8")
        self.verify()
        self.write_spec("draft")
        (self.project / "README.md").write_text("hi\n", encoding="utf-8")
        (self.project / "out.log").write_text("log\n", encoding="utf-8")
        self.assertEqual(self.stop(), 0)
        self.commit()
        self.assertEqual(self.stop(), 0)

    def test_fingerprint_leaves_repository_untouched(self) -> None:
        (self.project / "src" / "new.py").write_text("y = 1\n", encoding="utf-8")
        git_dir = self.project / ".git"

        def snapshot() -> dict:
            return {p: p.read_bytes() for p in git_dir.rglob("*") if p.is_file()}

        before = snapshot()
        self.verify()
        self.assertEqual(snapshot(), before)

    def test_session_without_code_changes_can_stop(self) -> None:
        self.code.write_text("x = 2\n", encoding="utf-8")
        self.start()
        self.assertEqual(self.stop(), 0)
        self.code.write_text("x = 3\n", encoding="utf-8")
        self.assertEqual(self.stop(), 2)

    def test_new_session_is_not_gated_for_earlier_changes(self) -> None:
        self.start()
        self.verify()
        self.code.write_text("x = 2\n", encoding="utf-8")
        self.commit()
        for source in ("startup", "clear", "fork"):
            with self.subTest(source):
                self.start(source, source=source)
                self.assertEqual(self.stop(source), 0)

    def test_missing_session_start_does_not_force_verify(self) -> None:
        self.verify(test="fail")
        self.code.write_text("x = 2\n", encoding="utf-8")
        self.assertEqual(self.stop("unseen"), 0)
        self.code.write_text("x = 3\n", encoding="utf-8")
        self.assertEqual(self.stop("unseen"), 2)

    def test_local_settings_are_not_code(self) -> None:
        self.start()
        (self.project / ".claude").mkdir()
        (self.project / ".claude" / "settings.local.json").write_text("{}", encoding="utf-8")
        self.assertEqual(self.stop(), 0)

    def test_generated_xcode_files_do_not_count_as_code(self) -> None:
        proj = self.project / "App.xcodeproj"
        proj.mkdir()
        (proj / "project.pbxproj").write_text("old\n", encoding="utf-8")
        (self.project / "project.yml").write_text("name: App\n", encoding="utf-8")
        self.commit()
        self.start()
        (proj / "project.pbxproj").write_text("regenerated\n", encoding="utf-8")
        self.commit()
        self.assertEqual(self.stop(), 0)
        (self.project / "project.yml").write_text("name: App2\n", encoding="utf-8")
        self.commit()
        self.assertEqual(self.stop(), 2)

    def test_resume_keeps_the_baseline(self) -> None:
        self.start()
        self.code.write_text("x = 3\n", encoding="utf-8")
        self.start(source="resume")
        self.assertEqual(self.stop(), 2)

    def test_failed_verify_blocks_only_its_own_session(self) -> None:
        self.start()
        self.verify(test="fail")
        self.assertEqual(self.stop(), 2)
        self.start("s2")
        self.assertEqual(self.stop("s2"), 0)

    def test_anti_loop_allows_after_repeated_blocks(self) -> None:
        self.start()
        self.code.write_text("x = 2\n", encoding="utf-8")
        self.assertEqual([self.stop() for _ in range(4)], [2, 2, 2, 0])


if __name__ == "__main__":
    unittest.main(verbosity=2)