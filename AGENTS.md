# AGENTS.md

This repo supports Claude Code, GitHub Copilot (CLI + VS Code), Cursor, OpenCode (via `npx skills`), and ChatGPT/Codex.

When adding/removing skills or agents, keep all plugin registries up to date.

Maintenance:
1. Update all plugin manifests — always, never just one:
   - `.claude-plugin/plugin.json`: add/remove the path in the `skills` or `agents` array
   - `.codex-plugin/plugin.json`: skills are discovered from `./skills/`, but the Codex listing must still be kept current — update `interface.longDescription`, `keywords`, and `defaultPrompt` (max 3 prompts, OpenAI limit) to reflect added/removed coverage
   - `.cursor-plugin/plugin.json`: skills are discovered from `./skills/`; keep `description`/`keywords` current
   - GitHub Copilot CLI / VS Code read `.claude-plugin/`; `npx skills` discovers `skills/*/SKILL.md` (directory name must match frontmatter `name`) — no extra files
   - Versions are kept in sync across all manifests and `.claude-plugin/marketplace.json` by `./scripts/bump-version.sh`
2. Run `./scripts/validate-marketplace.sh`
3. Regenerate the compressed index: `./scripts/generate-skill-index-snippets.sh`
4. Package for distribution: `./scripts/build.sh`

See `CLAUDE.md` for more details.

## How-to: update skills from docs.duendesoftware.com changes

Use this when asked to "update the skills from the docs since `<SHA>`". It is a maintainer procedure, not a skill: never add it under `skills/`.
Input: `BASE_SHA`, the last docs commit the skills reflect. Last used: `fb5f9190661519471c08bed02ea215be5e3c6685` (December 8, 2026, release 0.5.0); start the next run from there.

### 1. Gather the docs diff
- Docs repo: `~/Projects/Duende/docs.duendesoftware.com`. Fetch `main` over https (`git fetch https://github.com/DuendeSoftware/docs.duendesoftware.com main`) and create a detached worktree of `FETCH_HEAD` in the session temp dir, so the user's checkout stays untouched.
- Content lives in `astro/src/content/docs/<path>`; live URL is `https://docs.duendesoftware.com/<path without extension>/` (`index.md(x)` maps to the folder URL).
- Produce: `git diff -M -w --name-status`, `--numstat` and a full patch for `astro/src/content/docs`, plus `git log --oneline BASE_SHA..FETCH_HEAD`. Most changes are noise (`.md` to `.mdx` renames, components, link fixes); only substantive technical changes matter.
- Write a shared brief file (paths to the worktree and diff files, rules below) and point every subagent at it.

### 2. Inventory and update (parallel, by skill group)
- Split the skills into about five groups by docs area (upgrades and deployment; storage, Spaces and stores; user management, SAML and sessions; tokens, configuration and UI; BFF, token management and general) and give each group to one implementation agent.
- Each agent: maps docs changes to its skills, updates `SKILL.md` and `docs/*.md`, fixes now-wrong eval assertions, and adds 1–3 evals (next free id) for major new content. Rules: verify facts against the docs source; use new page URLs; don't touch manifests, README or scripts; no git commands; no eval runs; recommend, don't create, new skills.
- Then: check every SKILL.md is under 40 KB (extract sub-documents per CLAUDE.md if not), check for old edition names (Starter/Business/Enterprise as current editions), and verify every `docs.duendesoftware.com` URL in `skills/` returns 200.
- New skills: follow "Adding New Skills" in CLAUDE.md (all manifests, `run-all-evals.sh`, index script).
- **Stop and confirm with the user** before running evals.

### 3. Keep skills lean: link to the docs instead of copying reference material
Keep curated patterns, working code, pitfalls and version gotchas in the skill. Replace reference-style bulk (option tables, member lists) with a 1–3 line summary plus a verified deep link. Never remove a fact an eval assertion relies on: evals run offline.

### 4. Run evals in the agent harness (not GitHub Models)
`scripts/harness-evals.sh` mirrors the output format of `run-evals.sh` (`response.md`, `grading.json`, `benchmark.json`). With iteration `N` (next free number) and model `M`:
1. `./scripts/harness-evals.sh prep N` writes per eval `prompt.md`, `with_skill/system.md` (SKILL.md plus tagged sub-documents) and `assertions.json`.
2. **Answer with skill**: one subagent per skill, **pinned to model M** (set the subagent `model`; never rely on inheritance, and record the exact model id). It reads only that eval's own `with_skill/system.md` and `prompt.md` and writes `with_skill/outputs/response.md`.
3. **Answer baseline**: one subagent per skill, same model. It reads only `prompt.md` and writes `without_skill/outputs/response.md`. Answerers must never open `assertions.json`.
4. **Grade**: one subagent per skill (launch each only once), same model. It grades both responses against every assertion and writes `grading.json` as `{"assertions":[{"assertion","pass","rationale"}]}`, with specific per-assertion rationales (no scripted placeholders).
5. Check that the assertion text and count in each `grading.json` match `assertions.json` (subagent totals in replies are often wrong; trust the files).
6. For every with-skill failure decide: (A) the skill lacks or buries a true fact, so add it prominently; (B) the assertion is pedantic, so reword it to test practical behaviour; (C) the assertion is wrong against the docs, so fix it. Then re-prep, re-answer the affected skills (whole skill if the skill text changed) and re-grade only those. Repeat until with-skill is 100%.
6b. **Fairness audit (don't skip):** review every failed *baseline* assertion too. When an assertion rejects a correct answer only because it demands one literal API, name or phrasing where an equivalent is valid (e.g. `AddAuthorization` vs `AddAuthorizationBuilder().SetFallbackPolicy`, a policy named `admin` vs any policy requiring the admin role), rewrite it to accept the verified equivalents. Assertions that mirror the skill's wording rather than behaviour are fixed the same way. Check assertions against the docs: if an assertion encodes an API that doesn't exist, fix the assertion **and** the skill, then re-answer that skill. Re-grade both variants of every changed eval. Never loosen genuine misses.
7. `./scripts/harness-evals.sh finalize N <model-id>` builds `benchmark.json` per skill and removes the prep files.
8. Update the README "Results" section: overall and per-skill table for iteration N, with the previous iteration in comparison columns and the exact model id.

### 5. Release
`./scripts/bump-version.sh X.Y.Z`, `./scripts/validate-marketplace.sh`, `./scripts/generate-skill-index-snippets.sh --update-readme`, `./scripts/build.sh`. Upload files land in `dist/` (`duende-skills-claude-vX.Y.Z.tar.gz`, `-codex-vX.Y.Z.zip`, `-cursor-vX.Y.Z.zip`). Update "Last used" above with the new docs SHA. Leave committing and tagging to the user unless asked.
