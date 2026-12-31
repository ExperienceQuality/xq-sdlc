---
name: intent
description: Draft feature intent for xq-sdlc — ask which repos are touched, then single-repo intent.md and summary.md or hand off cross-repo. Use at the start of Plan when turning an idea into an approved intent.
---

# intent

Turn a feature idea into an **intent** artifact. Always discover repo scope from the person first; never guess participating repos.

Canonical paths, approval rules, and cross-repo parent issues: [docs/artifacts.md](docs/artifacts.md) in the xq-sdlc framework repo, or the consumer copy under `.claude/xq-sdlc/templates/` plus repo `CLAUDE.md`.

## Agent rules (approval)

You may set artifact `status` to `draft` or `in-review` only — **never** `status: approved`. When handing off, tell the person to set `status: approved` and fill `approved_by` / `approved_at` if they agree.

## Prerequisites

Stop and tell the person to run `install.sh` and the **setup** skill if missing:

- `.xq-sdlc/config.yml`
- `intent/` directory
- `.xq-sdlc/VERSION`

## Step 1 — Repo scope (mandatory, every time)

Ask exactly:

> Which repos does this feature touch?

**Wait** for the person’s answer. Do not draft files, infer repos from the idea, or continue until they respond.

| Answer | Path |
|--------|------|
| **Only this repo** (one repo named, or clearly “this repo only”) | [Single-repo workflow](#single-repo-workflow) below |
| **Two or more repos** | [Cross-repo handoff](#cross-repo-handoff) below |

If the answer is ambiguous (e.g. “maybe two repos”), ask a short follow-up until the list is explicit.

## Single-repo workflow

1. **Feature slug** — Agree a **kebab-case** slug with the person (or derive from the idea and confirm). The slug must match the folder `intent/<feature-slug>/` and frontmatter `feature:` on all stage files.

2. **Clarifying questions** — If problem, outcome, or constraints are unclear, ask before writing.

3. **Template** — Read `.claude/xq-sdlc/templates/intent.md` (installed from xq-sdlc `templates/intent.md`). Create or update `intent/<feature-slug>/intent.md`:
   - YAML: `feature`, `stage: design`, `status: draft` (never `approved`).
   - Fill sections: Problem, Who is affected, Desired outcome, Constraints, Open questions.
   - If the folder already exists, **merge** updates; do not discard prior decisions without the person’s direction. If existing content was `approved` and you change body text, set `status: draft` in the same edit (approval lock).

4. **`summary.md`** — Create or rewrite `intent/<feature-slug>/summary.md` with **no** approval frontmatter. Use exactly four level-2 sections in order (see [Summary format](#summary-format)).

5. **Handoff** — Set `intent.md` to `status: in-review`. Explain that a **person** must review and set `status: approved` with `approved_by` and `approved_at` before the **spec** skill runs.

6. **Exploration** — For open-ended product or UX exploration before intent is stable, prefer Anthropic’s **feature-dev** plugin (`feature-dev`) instead of expanding this skill; return here to capture the result in `intent.md`.

## Cross-repo handoff

Do **not** create `intent.md` on disk for cross-repo features (intent lives on the parent issue body per #8).

1. Collect from the person: feature slug, the **exact** repo list they already gave, and enough narrative for intent sections.
2. Read `parent_repo` from `.xq-sdlc/config.yml` (default `ExperienceQuality/.github`).
3. **Stop** this skill and hand off to the cross-repo intent flow — **issue #17** (not implemented in v1 yet). Tell the person:
   - A parent issue will be created/updated in `parent_repo` using template `.claude/xq-sdlc/templates/parent-issue.md`.
   - Intent YAML on the issue body holds `feature`, `repos`, and `status` (only David sets `approved` on parent intent).
   - After #17 ships, run that skill with the repo list unchanged.
4. If this repo is one of the listed participants, you may still create or update **only** `intent/<feature-slug>/summary.md` for **this repo’s slice** (link to the parent issue URL in Decisions/Open), without writing `intent.md` here.

## Summary format

```markdown
# <feature-slug>: current state

## Decisions in force

## Done

## Open

## Next
```

Keep under ~40 lines total. Update **Decisions in force** and **Next** when handing off (e.g. “awaiting intent approval”, or “cross-repo: waiting for parent intent via #17”).

## Out of scope

- Writing `spec.md`, `plan.md`, or code.
- Creating or editing parent issues, shared spec comments, or sub-specs (#17, #14 cross-repo automation beyond handoff).
- Setting `status: approved` on any artifact.

## Reference

- Templates: `.claude/xq-sdlc/templates/intent.md`, `parent-issue.md`
- Downstream: **spec** skill after intent is `approved`