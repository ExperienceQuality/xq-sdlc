---
name: finish
description: After a feature PR has merged, remove its git worktree, check out main, pull latest, and delete the local feature branch. Use only once the PR is merged.
---

# finish

Clean up after a feature whose pull request has **merged**. The steps are: confirm the merge, remove the feature worktree, switch to `main` and pull, then delete the feature branch. Every step is a safe, non-forcing git operation. Stop and report on any unexpected state.

## Agent rules

- Run this only after the PR is merged. Never run it for an open or closed-unmerged PR.
- Never force anything: no `git worktree remove --force`, no `git branch -D`, no `git reset --hard`, no `git push --force`.
- Do not delete the remote feature branch unless the person asks. Say so in the report if it still exists.
- Do not touch worktrees or branches other than the feature's.

## Inputs

- **Feature branch**: the branch the PR was opened from. If the person did not name it, use the current branch of the feature worktree, or the branch in `intent/<feature-slug>/` context. If it is still unclear, ask.
- **Base branch**: `main` unless the person says otherwise.

## Steps

1. **Confirm the merge.** Run `gh pr list --head <feature-branch> --state merged --json number,mergedAt,url`.
   - If no merged PR is found, stop. Report that the PR is not merged yet.
2. **Find the worktree.** Run `git worktree list --porcelain` and find the entry whose `branch refs/heads/<feature-branch>` line matches.
   - If no worktree has the branch, skip step 3 and go to step 4.
   - If the matching worktree is the main checkout, stop. Do not remove it.
3. **Check the worktree is clean.** Run `git -C <worktree-path> status --porcelain`.
   - If there is output, stop and report the uncommitted files. Do not discard them.
   - Otherwise run `git worktree remove <worktree-path>` (no `--force`), then `git worktree prune`.
4. **Switch to the base branch and pull.** From the main checkout, run `git checkout main` then `git pull --ff-only origin main`.
   - If the pull is not a fast-forward, stop and report. Do not merge or rebase.
5. **Delete the local feature branch.** Run `git branch -d <feature-branch>`. Git refuses unless the branch is merged into its upstream or HEAD, which is the safe behavior.
   - If git refuses, stop and report. Do not use `-D`.
6. **Verify.** Run `git worktree list`, `git branch --list <feature-branch>` (should print nothing), and `git status` (should be on `main` and clean).

## Report

A short list of what was done, for example:

| Step | Result |
|------|--------|
| PR merged | #<number> at <mergedAt> |
| Worktree removed | `<path>` or "none found" |
| Checked out main and pulled | fast-forward to `<sha>` |
| Local branch deleted | `<feature-branch>` |
| Remote branch | kept, or deleted if asked |

If any step stopped, name the step, the evidence, and what the person needs to decide.

## Out of scope

- Opening, merging, or approving PRs. Those belong to the person or to CI.
- Running **build** or **verify** again.
- Editing `intent/` artifacts.
