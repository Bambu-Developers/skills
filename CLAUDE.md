# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repository is

This is a collection of **Claude Code Agent Skills** authored at Bambu. There is no application to build, lint, or run — every artifact is Markdown that Claude Code itself consumes at runtime. "Editing code" here means editing skill definitions and their supporting reference material.

## Skill anatomy

Each top-level directory is one self-contained skill:

```
<skill-name>/
  SKILL.md          # required entry point
  rules/*.md        # optional: numbered, progressively-disclosed rule files
  templates/*.md    # optional: skeletons + per-section recipes
```

- `SKILL.md` starts with YAML frontmatter containing exactly `name` (must match the directory name, kebab-case) and `description`. The `description` is the only thing Claude sees when deciding whether to load the skill, so it must enumerate concrete trigger phrases and the situations that should activate it — write it as a routing signal, not a summary.
- The body is instructions addressed to a future Claude instance, not end-user docs. It says when to load, how to apply step-by-step, and what the hard constraints are.
- Supporting files are referenced by relative path from `SKILL.md` (e.g. `rules/01-dto-testing.md`, `templates/README.template.md`) and loaded on demand — keep `SKILL.md` as the index and push detail into them.

## Conventions that span the skills

- **Rule files are numbered** (`01-`, `02-`, …) and `SKILL.md` carries a rule-index table mapping number → one-line summary → filename. Keep the table in sync when adding or reordering rules.
- **Canonical-pattern style**: each rule states the rule in one sentence, then shows a single copy-pasteable code block under a `## Canonical pattern` / `## Canonical setup` heading. Patterns are presented as overrides that win over generic framework advice when they conflict.
- **Templates use `{{PLACEHOLDER}}` tokens** filled at generation time; `templates/section-recipes.md` documents how to render each one and which are conditionally omitted. A skill that emits files must never leave an unsubstituted `{{...}}`.
- Skills are designed to be **bilingual-aware** (Spanish/English trigger phrases) and to match the language of existing project artifacts rather than forcing one.

## Existing skills

- `bambu-agent-generator/` — creates Claude Code subagents (`.claude/agents/<name>.md`) with the Bambu agent anatomy (least-privilege `tools` derived from the steps, a central discipline that turns the role's most expensive mistake into a mandatory classification visible in the deliverable, every rule with its why, nothing that rots, fixed deliverable structure) wired to a git-versioned persistent-memory protocol, and audits/improves existing agents against a rubric, proposing changes as a diff for approval. Has `references/` (anatomy, rubric), `templates/AGENT.template.md`, `scripts/lint-agent.sh` (deterministic structural lint), and `assets/memory/` (`memory.sh` + `PROTOCOL.md`, copied into the target repo when missing). Written in Spanish.
- `bambu-angular-file-architecture/` — domain- and design-system-agnostic file architecture for standalone Angular apps (v17+): four layers (`core/`, `shared/ui/`, `layouts/`, `features/`) with a verifiable membership rule each and an explicit dependency direction, the `model` / pure-`rules` / `repository` + `InjectionToken` / single-mock domain-module pattern, one lazy `*.routes.ts` per area, file-naming rules, and a single project barrel. Has `references/` (domain module, routing/chunks, an eleven-point review checklist with the `grep` for each violation) and `scripts/scaffold-architecture.sh` (parameterized by selector prefix, domain, and areas; idempotent). Written in Spanish, like the project it was distilled from.
- `bambu-nest-rules/` — infrastructure-agnostic conventions for a Bambu NestJS + Prisma backend (project layout, dynamic-module libs, typed envs via Zod, DTOs with i18n + Swagger, one-service-per-action, i18n setup, service-layer error handling, PrismaService usage, thin controllers, CASL ability-matrix authorization, global exception filters, event-driven side effects). Deliberately says nothing about deployment target or secrets-management product — those stay in the consumer repo or a dedicated infra skill.
- `bambu-nest-test/` — unit-testing patterns for a NestJS + Prisma + nestjs-i18n monorepo (DTO / service / controller / module tests). The patterns it documents are specific to that *consumer* monorepo, not to this repo.
- `bambu-nest-api-guide/` — read-only-on-git skill for that same NestJS + Prisma monorepo: diffs a git range, classifies every touched endpoint (new/modified/removed) and breaking vs. additive changes, then publishes a frontend-facing API integration guide as an Artifact. Specific to that *consumer* monorepo, not to this repo.
- `bambu-nest-security-setup/` — project- and infra-agnostic runtime hardening for any NestJS backend, in setup or audit mode: global DTO validation (whitelist/forbidNonWhitelisted + bounds), input sanitization on write (plain + allowlisted rich text, safe queries and uploads), `@nestjs/throttler` (global guard, Redis storage, per-endpoint presets, i18n 429), CORS from an env allowlist, helmet/strict CSP, and CSRF only when auth is cookie-based (documented N/A with header tokens). Detects the stack first (adapter, auth style, proxy, Redis) and never weakens a control to make something work. Complements `bambu-nest-rules` (env/DTO/authz conventions) and `bambu-security-setup` (Snyk in CI).
- `bambu-git-flow/` — enforces Bambu's internal Branching Strategy Policy (v0.1, draft) in any org repo: infers branch type, validates the `<type>/<module>-<description>[-<ticket>]` naming convention, and opens draft PRs with the right base/merge-method/version-label after running the policy's pre-checks (open-PR count, diff size, oversized files). Never merges, approves, force-pushes, or bypasses protections — those stay human decisions. Project-agnostic in the sense that it applies to any Bambu repo, but encodes a Bambu-specific policy, not a generic git workflow.
- `bambu-readme-generator/` — language-agnostic root `README.md` generator that autodiscovers stack, layout, and scripts from the filesystem.
- `bambu-reporte-pr/` — daily 8h work log (bitácora) from the user's authored PRs, reviewed PRs and local commits in a date range, for logging hours or requesting cards in RAD. Has `scripts/reporte-pr-datos.sh` (collects the data via `gh` + `jq`; macOS-only because it uses BSD `date`) and a `README.md` with install, usage and troubleshooting. Its frontmatter also carries `argument-hint` and `allowed-tools` so it runs as `/bambu-reporte-pr [start] [end]` without a permission prompt per command. Written in Spanish.
- `bambu-security-setup/` — bootstraps (or audits) Snyk dependency-scanning CI for any repo: detects package manager/runtime/monorepo layout, generates the blocking GitHub Actions workflow + weekly schedule, `.snyk` CODEOWNERS, `SNYK_TOKEN` secret, and security-team access. Project-agnostic, like `bambu-terraform-aws`.
- `bambu-terraform-aws/` — reusable, project-agnostic conventions for generating, modifying, and reviewing Terraform infrastructure on AWS (modules, environments, VPC/networking, security groups, tagging, interchangeable compute layer).
- `bambu-worktree/` — project-agnostic: creates an isolated `git worktree` under `.worktrees/<feature>/` with its own branch, from a short requirement description or an explicit branch name, so several requirements can progress in parallel without repeated stash/checkout in the same working directory.
- `bambu-documentos/` — generates editable Word (`.docx`) documents with Bambú Tech Services' visual identity (cover, logo header, numbered footer, index, tables, signatures) from a JS data file. Has `templates/` (minuta, informe, propuesta, manual — JS data skeletons with `‹ ›` placeholders, not `{{}}` tokens), `references/` (data schema, per-type writing guide), `scripts/build_doc.js` (the engine; validates input before writing; requires the `docx` npm package) and `assets/` (logos, footer bar, fonts — don't modify). Never invents cover data. Written in Spanish.
- `bambu-e2e-test-matrix/` — generic manual E2E QA orchestrator: explores a web app, builds an approvable test matrix, then runs it in batches via Playwright MCP (one module per sub-agent), records continuous video evidence, checkpoints/resumes runs, optionally diffs against Figma and runs SAST, and closes with a score + ranking. Unlike the other skills it has `scripts/`, `references/` (incl. `agents/` sub-agent profiles), and `assets/templates/`, and requires the Playwright MCP configured via its `scripts/setup.sh`.
- `bambu-snyk-dependency-hardening/` — portable, project-agnostic decision framework for triaging and remediating Snyk (or equivalent SCA) findings in third-party dependencies: upgrade-vs-exception decision tree, safe-upgrade verification, `.snyk` ignore-entry format, and severity-based expiration policy. Has its own `README.md` explaining how it triggers (automatic vs. explicit).
- `bambu-spec-define/` + `bambu-spec-implement/` — project-agnostic spec-driven-design pair. `bambu-spec-define` is the deliberately slow half: Socratic, section-by-section authoring of a `SPEC NN` file from `templates/SPEC.template.md` (see `templates/section-recipes.md`), plus the Draft → In review → Approved → Implemented → Obsolete lifecycle gate, and it owns the `<specs-dir>/STATE.md` board (generated half — status table, ready/blocked, critical path, ASCII + conditional Mermaid graph — between `spec-state:generated` markers; narrative half below them preserved verbatim; `scripts/state-check.sh` verifies the board against the files). `bambu-spec-implement` is the fast half: refuses to start unless the spec (and everything in its `Depends on:`) is Approved, executes the spec's contract as written, flips it to Implemented on completion, and updates only that spec's row in `STATE.md` — the one sanctioned exception to "regenerate the board, never patch a row". Never merge their responsibilities — the define skill never writes application code, the implement skill never edits a spec's substantive sections.
- `bambu-playwright-qa-e2e/` — generates and updates automated Playwright E2E specs for a critical flow or a specific component, in any web framework (detects it first, never assumes). Confirms accessible names, error conditions, and framework-specific form gotchas against the real UI (via Playwright MCP or the dev server) before writing a single spec; covers happy paths plus a systematic field-type edge-case catalog; handles authenticated flows via `storageState`. Complementary to `bambu-e2e-test-matrix`, not a replacement: that one is a manual QA orchestrator that explores and scores an app; this one authors the versioned regression suite a project's CI actually runs.

## When editing or adding skills

- Keep `name` frontmatter === directory name, or the skill won't resolve.
- Treat the `description` as the highest-leverage field — if a skill isn't triggering, the fix is almost always there.
- Don't add build config, package manifests, or CI here; this repo intentionally has none. The `.gitignore` covers generic editor/OS noise only.
</content>
</invoke>
