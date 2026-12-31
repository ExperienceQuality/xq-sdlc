---
name: spec
description: Draft feature spec for xq-sdlc from approved intent — single-repo spec.md or cross-repo shared spec comment on the parent issue. Use in Design after intent approval, before plan.
---

# spec

Turn **approved** intent into a **spec** (single-repo file or cross-repo shared spec comment). Downstream **plan** needs an approved spec.

Canonical rules: [docs/artifacts.md](docs/artifacts.md) (parent comment markers, cascade, upstream checks).

## Agent rules (approval)

Set `status` to `draft` or `in-review` only — **never** `approved`. On cross-repo shared spec, only David sets `approved` on the comment YAML. Tell the approver how to edit and approve.

## Prerequisites

- Install + **setup** skill completed (`.xq-sdlc/config.yml`, `intent/`).
- Know the **feature slug** and whether the feature is single-repo or cross-repo (from intent or the person).

## Choose path

| Signal | Path |
|--------|------|
| `intent/<slug>/intent.md` exists, no `parent` on future spec | [Single-repo](#single-repo) |
| No local `intent.md`; parent issue lists this repo in `repos` | [Cross-repo](#cross-repo) |
| Unclear | Ask the person; do not guess repo list |

## Single-repo

1. **Upstream** — Read `intent/<feature-slug>/intent.md`. Parse YAML `status`.
   - If not `approved`, **stop** and explain that intent must be `approved` (with `approved_by` / `approved_at`) before spec work.
   - If intent is `draft` or `in-review`, **stop** with the same message.

2. **Template** — `.claude/xq-sdlc/templates/spec.md` → `intent/<feature-slug>/spec.md`:
   - `feature`, `stage: design`, `status: draft`.
   - Requirements, Design, Acceptance criteria, Out of scope — concrete enough for **plan** to break into steps.

3. **Existing spec** — If `spec.md` exists and was `approved`, any content edit must set `status: draft` in the same edit.

4. **`summary.md`** — Rewrite per [summary format](#summary-format) for this repo.

5. **Handoff** — Set `spec.md` to `status: in-review`. Ask a **person** to set `status: approved` when satisfied.

## Cross-repo

1. **Config** — Read `parent_repo` from `.xq-sdlc/config.yml`. Resolve parent issue (number or URL from person / `summary.md`).

2. **Parent intent** — Fetch issue body from `parent_repo`. Parse leading YAML: `feature`, `repos`, `status`.
   - If `status` is not `approved`, **stop** and explain parent intent must be approved first.
   - Use **only** repos listed in parent intent; never add or infer repos.

3. **GitHub comments** — List **all** comments on the parent issue (paginate until complete). For each marker, exactly one comment must exist ([docs/artifacts.md](docs/artifacts.md)):
   - `<!-- xq-sdlc:spec -->` — shared spec
   - `<!-- xq-sdlc:summary -->` — whole-feature summary
   If duplicate markers, **stop** and ask David to resolve.

4. **Shared spec comment** — Template: `.claude/xq-sdlc/templates/parent-spec-comment.md`.
   - If no spec comment: create comment whose **first line** is exactly `<!-- xq-sdlc:spec -->`, then YAML + body, `status: draft`.
   - If exists: edit **in place** by comment ID; keep marker as first line.
   - If existing shared spec was `approved` and you change content, set `status: draft` in the same edit.
   - Write cross-repo requirements, design, acceptance criteria, out of scope.

5. **Parent summary comment** — Create or rewrite the comment starting with `<!-- xq-sdlc:summary -->` using `.claude/xq-sdlc/templates/parent-summary-comment.md` (four sections for the **whole feature**). **Do not** change the intent issue body.

6. **Local summary** — Update `intent/<feature-slug>/summary.md` for this repo’s slice; link parent issue.

7. **Handoff** — Set shared spec YAML to `status: in-review`. Tell **David** to approve by editing that comment (`status: approved`, `approved_by`, `approved_at`).

8. **Sub-specs (#18)** — Do **not** create or update `intent/<slug>/spec.md` sub-specs until the shared spec comment is `status: approved`. If the person asks for sub-specs before that, **stop** and state that shared spec must be approved first; per-repo sub-specs are handled by #18.

## Upstream re-check

Before writing, if intent (file or parent body) is no longer `approved`, set local `spec.md` to `draft` if present, explain cascade, and **stop**.

## Summary format

Same four sections as [docs/artifacts.md](docs/artifacts.md): `# <feature-slug>: current state`, then `Decisions in force`, `Done`, `Open`, `Next`.

## Out of scope

- Per-repo sub-spec authoring (#18), cross-repo gap check (#19), hooks, plan/build/verify.
- Setting `status: approved` anywhere.

## Reference

- Downstream: **plan** skill after spec (or shared spec + sub-spec when #18 applies) is `approved`