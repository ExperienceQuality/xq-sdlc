#!/usr/bin/env python3
"""SessionStart: remember the code as it was, so Stop only gates sessions that change it (#21)."""
from __future__ import annotations

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from common import FINGERPRINT_UNAVAILABLE, project_dir, read_hook_input, working_tree_state
from gate_state import MAX_SESSIONS, STATE_FILE, load_json, now, save_json


def main() -> None:
    hook_input = read_hook_input()
    session_id = hook_input.get("session_id")
    if not session_id:
        sys.exit(0)
    project = project_dir(hook_input)
    state_path = project / STATE_FILE
    state = load_json(state_path)
    sessions = state.get("sessions") or {}
    if session_id in sessions:
        # Resumed or compacted: keep the original baseline
        sys.exit(0)

    baseline = None
    if hook_input.get("source") != "startup" and sessions:
        # /clear and forks continue earlier work, which may still need verifying
        baseline = list(sessions.values())[-1]
    if baseline is None:
        tree = working_tree_state(project)
        if tree is None or tree == FINGERPRINT_UNAVAILABLE:
            sys.exit(0)
        baseline = {"tree": tree, "started_at": now()}

    sessions[session_id] = baseline
    state["sessions"] = dict(list(sessions.items())[-MAX_SESSIONS:])
    save_json(state_path, state)


if __name__ == "__main__":
    main()
