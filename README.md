# Duende Agent Skills

A set of agent skills and specialized agents for Duende IdentityServer, Backend-for-Frontend (BFF), and identity/access management development. Covers OAuth 2.0, OpenID Connect, Duende, token management, ASP.NET Core authentication and authorization, and related skills needed to build production-grade identity infrastructure.

> ## Your Feedback 🗣️
>
> We would love to hear your feedback about these skills! What's working? What's not? What's missing?
>
> For questions, feedback, or community discussions, visit the [Duende Community](https://duende.link/community).

## Installation

You can use several AI coding assistants that support skills/agents.

### Claude Code (CLI)

[Official Docs](https://code.claude.com/docs/en/discover-plugins)

Run these commands inside the Claude Code CLI:

```
/plugin marketplace add DuendeSoftware/duende-skills
/plugin install duende-skills
```

To update:
```
/plugin marketplace update
```

> **Recommended:** Also install [dotnet-skills](https://github.com/Aaronontheweb/dotnet-skills) for general .NET development coverage:
> ```
> /plugin marketplace add Aaronontheweb/dotnet-skills
> /plugin install dotnet-skills
> ```

### GitHub Copilot CLI

[Official Docs](https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/plugins-finding-installing)

Copilot CLI reads the Claude-format marketplace in `.claude-plugin/`, so the same plugin installs directly:

```bash
copilot plugin marketplace add DuendeSoftware/duende-skills
copilot plugin install duende-skills@duende-skills
```

Or from inside an interactive session: `/plugin marketplace add DuendeSoftware/duende-skills` then `/plugin install duende-skills@duende-skills`.

### VS Code / VS Code Insiders (Preview)

[Official Docs](https://code.visualstudio.com/docs/copilot/customization/agent-plugins)

> Plugin support in VS Code is a preview feature and subject to change.

Enable plugins and register the marketplace in `settings.json`:

```jsonc
{
  "chat.plugins.enabled": true,
  "chat.plugins.marketplaces": ["DuendeSoftware/duende-skills"]
}
```

Then type `/plugins` in Copilot Chat (or use the `@agentPlugins` filter in Extensions) to browse and install `duende-skills`. You can also use `/plugin marketplace add DuendeSoftware/duende-skills` in chat.

### Cursor

[Official Docs](https://cursor.com/docs/plugins)

The repository ships a Cursor plugin manifest (`.cursor-plugin/plugin.json`). Once the plugin is listed on the [Cursor Marketplace](https://cursor.com/marketplace), install it from the Customize page / marketplace panel in Cursor. Until then, or for local use, either use `npx skills` (below) or copy/symlink a checkout to `~/.cursor/plugins/local/duende-skills` and run **Developer: Reload Window**.

### ChatGPT / Codex

```bash
codex plugin marketplace add DuendeSoftware/duende-skills
```

### Any agent via `npx skills` (OpenCode, Copilot, Cursor, Codex, Claude Code, and [many more](https://github.com/vercel-labs/skills#supported-agents))

[vercel-labs/skills](https://github.com/vercel-labs/skills) installs skills for whichever coding agents it detects:

```bash
# Install all Duende skills (interactive: pick agents and project/global scope)
npx skills add DuendeSoftware/duende-skills

# Global, non-interactive, for a specific agent
npx skills add DuendeSoftware/duende-skills --all -g -a opencode -y

# List what is available
npx skills add DuendeSoftware/duende-skills --list

# Update / remove later
npx skills update
npx skills remove duende-bff
```

> `npx skills` installs **skills only**. The two agents in `agents/` (`identity-server-specialist`, `oauth-oidc-specialist`) are installed by the plugin routes above, or manually (see OpenCode below).

### Install a single skill

Every skill is a self-contained folder under `skills/`, so you can install just the ones you need:

```bash
# Any agent (OpenCode, Copilot, Cursor, Codex, Claude Code, ...)
npx skills add DuendeSoftware/duende-skills --skill duende-bff
npx skills add DuendeSoftware/duende-skills --skill duende-bff --skill token-management

# Equivalent, pointing at the folder directly
npx skills add https://github.com/DuendeSoftware/duende-skills/tree/main/skills/duende-bff
```

Copilot CLI / VS Code plugins and the Claude Code plugin are installed as a whole (all skills). To pick individual skills for Copilot manually, copy the folder into `.github/skills/` (project) or `~/.copilot/skills/` (global).

### OpenCode

[Official Docs](https://opencode.ai/docs/skills)

Recommended: `npx skills add DuendeSoftware/duende-skills -a opencode -g` (see above).

<details>
<summary>Manual installation (skills + agents)</summary>

```bash
git clone https://github.com/DuendeSoftware/duende-skills.git /tmp/duende-skills

# Global installation (directory names must match frontmatter 'name' field)
mkdir -p ~/.config/opencode/skills ~/.config/opencode/agents
for skill_file in /tmp/duende-skills/skills/*/SKILL.md; do
  skill_dir=$(dirname "$skill_file")
  skill_name=$(grep -m1 "^name:" "$skill_file" | sed 's/name: *//')
  mkdir -p ~/.config/opencode/skills/$skill_name
  cp "$skill_file" ~/.config/opencode/skills/$skill_name/SKILL.md
  # Copy bundled resources (docs/, references/, etc.) if present
  find "$skill_dir" -mindepth 1 -maxdepth 1 -type d -exec cp -r {} ~/.config/opencode/skills/$skill_name/ \;
done
cp /tmp/duende-skills/agents/*.md ~/.config/opencode/agents/
```

</details>

### Manual (GitHub Copilot and others)

```bash
git clone https://github.com/DuendeSoftware/duende-skills.git /tmp/duende-skills
# Project-level
mkdir -p .github/skills && cp -r /tmp/duende-skills/skills/* .github/skills/
# Global
mkdir -p ~/.copilot/skills && cp -r /tmp/duende-skills/skills/* ~/.copilot/skills/
```

> **Recommended:** Also install [dotnet-skills](https://github.com/Aaronontheweb/dotnet-skills) for general .NET development coverage.

---

## Skills Library

### Identity & OAuth

| Skill                               | Description                                                                                                                                                                                                                                        |
|-------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `aspnetcore-authentication`         | ASP.NET Core authentication middleware — OIDC, JWT Bearer, cookies, schemes, external providers                                                                                                                                                    |
| `aspnetcore-authorization`          | ASP.NET Core authorization — policies, IAuthorizationHandler, scope-based API authz, minimal APIs                                                                                                                                                  |
| `claims-authorization`              | Claims-based authorization — policies, requirement handlers, resource-based authz, claims transformation                                                                                                                                           |
| `duende-bff`                        | Backend-for-Frontend security framework for SPAs — session management, API proxying, token management                                                                                                                                              |
| `identity-security-hardening`       | Security hardening — key rotation, HTTPS, CORS, CSP, rate limiting, token lifetime tuning                                                                                                                                                          |
| `identity-testing-patterns`         | Testing IdentityServer integrations — WebApplicationFactory, mock token issuance, protocol validation                                                                                                                                              |
| `identityserver-api-protection`     | Protecting APIs — JWT bearer authentication, reference token introspection, scope-based authorization, DPoP/mTLS proof-of-possession, local API auth                                                                                               |
| `identityserver-aspire`             | Aspire AppHost orchestration — dependency graphs, authority URL wiring, health checks, multi-instance                                                                                                                                              |
| `identityserver-configuration`      | IdentityServer host configuration — clients, resources, scopes, signing credentials, server-side sessions, client types (M2M, interactive, SPA), grant types, API Scopes vs API Resources vs Identity Resources, and client authentication methods |
| `identityserver-dcr`                | Dynamic Client Registration — endpoint setup, validation, software statements, client stores                                                                                                                                                       |
| `identityserver-deployment`         | Production deployment — reverse proxy configuration, data protection, health checks, distributed caching, OpenTelemetry, logging                                                                                                                   |
| `identityserver-duende-storage`     | Duende Storage (preview) — AddStorage/AddConfigurationStorage/AddOperationalStorage, storage instances, config admin APIs, data extension schemas, CLI migrations, EF Core migration                                                               |
| `identityserver-hosting-setup`      | Setting up and hosting IdentityServer — DI registration, middleware pipeline, hosting patterns, license configuration, ASP.NET Identity integration                                                                                                |
| `identityserver-key-management`     | Cryptographic signing keys — automatic key management, data protection at rest, static key configuration, multi-instance deployment                                                                                                                |
| `identityserver-saml`               | SAML 2.0 Identity Provider — service provider registration, SSO/SLO flows, claim mappings, extensibility, production stores                                                                                                                       |
| `identityserver-sessions-providers` | Server-side sessions, session management/querying, inactivity timeout, dynamic identity providers, CIBA                                                                                                                                            |
| `identityserver-spaces`             | Spaces (preview) — multi-tenancy with isolated config/operational data per space, Duende.Spaces setup, ISpaceAdmin, origin/path resolution, issuer rules                                                                                           |
| `identityserver-stores`             | Persistent stores — EF Core configuration/operational stores, migrations, custom implementations                                                                                                                                                   |
| `identityserver-token-lifecycle`    | Token types, refresh token management, token exchange (RFC 8693), extension grants, IProfileService claims, lifetime best practices                                                                                                                |
| `identityserver-token-security`     | Advanced token security — DPoP, mTLS certificate binding, Pushed Authorization Requests (PAR), JAR, FAPI 2.0 compliance                                                                                                                            |
| `identityserver-ui-flows`           | Login, logout, consent, error, and federation gateway UI pages — IIdentityServerInteractionService, external providers, Home Realm Discovery                                                                                                       |
| `identityserver-upgrade-v7-to-v8`   | Upgrading from IdentityServer v7 to v8 — HybridCache, TimeProvider, CancellationToken, EF migrations, breaking changes                                                                                                                            |
| `identityserver-usermanagement`     | Duende User Management — passwordless auth (OTP, TOTP, passkeys), storage, IdentityServer integration, ASP.NET Identity migration                                                                                                                 |
| `identityserver4-migration`         | Migrating from IdentityServer4 to Duende IdentityServer v8 — NuGet packages, namespaces, API changes, EF Core schema migrations, signing keys, license configuration                                                                               |
| `oauth-oidc-protocols`              | OAuth 2.0 and OpenID Connect fundamentals — flows, PKCE, discovery, JWKS, introspection                                                                                                                                                            |
| `token-management`                  | Token lifecycle with Duende.AccessTokenManagement — caching, refresh, DPoP, HttpClientFactory integration                                                                                                                                          |

> **Looking for general .NET skills?** C# coding standards, concurrency patterns, EF Core, database performance, Aspire configuration, dependency injection, Playwright testing, snapshot testing, project structure, package management, and more are available in **[dotnet-skills](https://github.com/Aaronontheweb/dotnet-skills)**.

---

## Agents

| Agent                        | Description                                                                                                                                      |
|------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------|
| `identity-server-specialist` | Expert in Duende IdentityServer configuration, deployment, and troubleshooting. Clients, token flows, stores, key rotation, protocol compliance. |
| `oauth-oidc-specialist`      | Expert in OAuth 2.0 and OpenID Connect specifications. RFC guidance, flow selection, protocol debugging, security analysis, FAPI compliance.     |

---

## Skill Evaluation Benchmarks

Each skill is evaluated using 7–20 realistic prompts with concrete assertions. Every prompt is answered **with the skill loaded** and **without it** (baseline), then graded against the assertions. This measures the incremental value each skill provides over general LLM knowledge.

Run evals for all skills using GitHub Models (via `gh` CLI):

```bash
./scripts/run-evals.sh --iteration 8 --verbose
```

### Results — December 8, 2026 (claude-opus-5.5, iteration 7)

**323 evals across 27 skills — 1408 total assertions.** Previous run: iteration 6 (October 16, 2026, claude-opus-5.5), 1236 assertions across 26 skills.

| | With Skill | Without Skill | Delta |
|---|---|---|---|
| **Current (iteration 7)** | **1408/1408 (100%)** | **1035/1408 (73.5%)** | **+26.5%** |
| Previous (iteration 6) | 1236/1236 (100%) | 875/1236 (70.8%) | +29.2% |

Assertions were audited for fairness in iteration 7: assertions that rejected correct, equivalent baseline answers (for example a specific API overload or policy name) were rewritten to accept the equivalents, and both variants were re-graded.

Skills are sorted by current delta. The last two columns show the previous iteration (iteration 6) for comparison.

| Skill | Evals | With Skill | Without Skill | Delta | Prev. With | Prev. Without |
|-------|------:|------------|---------------|------:|------------|---------------|
| `identityserver-duende-storage` | 12 | 52/52 (100%) | 5/52 (9.6%) | **+90.4%** | 41/41 (100%) | 0/41 (0%) |
| `identityserver-usermanagement` | 11 | 48/48 (100%) | 12/48 (25%) | **+75.0%** | 39/39 (100%) | 7/39 (17.9%) |
| `identityserver-spaces` | 10 | 41/41 (100%) | 17/41 (41.5%) | **+58.5%** | 30/30 (100%) | 9/30 (30%) |
| `identityserver-saml` | 13 | 52/52 (100%) | 23/52 (44.2%) | **+55.8%** | 46/46 (100%) | 17/46 (37%) |
| `duende-cli` | 10 | 32/32 (100%) | 15/32 (46.9%) | **+53.1%** | — (new) | — (new) |
| `identityserver-upgrade-v7-to-v8` | 12 | 48/48 (100%) | 25/48 (52.1%) | **+47.9%** | 37/37 (100%) | 14/37 (37.8%) |
| `identityserver-token-security` | 14 | 65/65 (100%) | 39/65 (60%) | **+40.0%** | 51/51 (100%) | 32/51 (62.7%) |
| `identityserver-ui-flows` | 15 | 63/63 (100%) | 41/63 (65.1%) | **+34.9%** | 52/52 (100%) | 36/52 (69.2%) |
| `token-management` | 18 | 74/74 (100%) | 50/74 (67.6%) | **+32.4%** | 65/65 (100%) | 44/65 (67.7%) |
| `identityserver-key-management` | 12 | 53/53 (100%) | 37/53 (69.8%) | **+30.2%** | 49/49 (100%) | 36/49 (73.5%) |
| `identityserver-deployment` | 13 | 60/60 (100%) | 46/60 (76.7%) | **+23.3%** | 46/46 (100%) | 35/46 (76.1%) |
| `identityserver-sessions-providers` | 14 | 64/64 (100%) | 50/64 (78.1%) | **+21.9%** | 55/55 (100%) | 40/55 (72.7%) |
| `identityserver-token-lifecycle` | 11 | 48/48 (100%) | 38/48 (79.2%) | **+20.8%** | 43/43 (100%) | 38/43 (88.4%) |
| `identityserver-api-protection` | 9 | 37/37 (100%) | 30/37 (81.1%) | **+18.9%** | 33/33 (100%) | 19/33 (57.6%) |
| `identityserver4-migration` | 16 | 74/74 (100%) | 60/74 (81.1%) | **+18.9%** | 69/69 (100%) | 56/69 (81.2%) |
| `identityserver-stores` | 15 | 64/64 (100%) | 53/64 (82.8%) | **+17.2%** | 59/59 (100%) | 53/59 (89.8%) |
| `identityserver-dcr` | 8 | 40/40 (100%) | 34/40 (85%) | **+15.0%** | 40/40 (100%) | 29/40 (72.5%) |
| `identityserver-configuration` | 20 | 90/90 (100%) | 80/90 (88.9%) | **+11.1%** | 82/82 (100%) | 73/82 (89%) |
| `oauth-oidc-protocols` | 8 | 36/36 (100%) | 32/36 (88.9%) | **+11.1%** | 36/36 (100%) | 28/36 (77.8%) |
| `duende-bff` | 17 | 75/75 (100%) | 68/75 (90.7%) | **+9.3%** | 75/75 (100%) | 59/75 (78.7%) |
| `aspnetcore-authentication` | 9 | 37/37 (100%) | 34/37 (91.9%) | **+8.1%** | 37/37 (100%) | 31/37 (83.8%) |
| `identityserver-hosting-setup` | 9 | 40/40 (100%) | 37/40 (92.5%) | **+7.5%** | 36/36 (100%) | 32/36 (88.9%) |
| `identity-testing-patterns` | 12 | 59/59 (100%) | 56/59 (94.9%) | **+5.1%** | 59/59 (100%) | 45/59 (76.3%) |
| `claims-authorization` | 11 | 47/47 (100%) | 45/47 (95.7%) | **+4.3%** | 47/47 (100%) | 42/47 (89.4%) |
| `identity-security-hardening` | 10 | 46/46 (100%) | 45/46 (97.8%) | **+2.2%** | 46/46 (100%) | 42/46 (91.3%) |
| `identityserver-aspire` | 7 | 32/32 (100%) | 32/32 (100%) | **+0.0%** | 32/32 (100%) | 30/32 (93.8%) |
| `aspnetcore-authorization` | 7 | 31/31 (100%) | 31/31 (100%) | **+0.0%** | 31/31 (100%) | 28/31 (90.3%) |

---

## Key Principles

- **Security by Default** — PKCE enforced, no implicit flow, short-lived access tokens, refresh token rotation
- **Protocol Compliance** — OAuth 2.0 Security BCP, OpenID Connect Core, RFC-grounded guidance
- **Type Safety** — Strongly-typed IDs for clients, resources, scopes; nullable reference types throughout
- **Testable Architecture** — DI everywhere, WebApplicationFactory for integration tests, no static state
- **Production Patterns** — Key rotation, data protection, health checks, structured logging

---

## Support

For questions, feedback, or community discussions, visit the [Duende Community](https://duende.link/community).

---

## Contributing

When adding new skills, use the appropriate prefix:
- `identityserver-*` for IdentityServer configuration/stores
- `duende-*` for Duende product integrations (BFF, AccessTokenManagement)
- `aspnetcore-*` for ASP.NET Core auth/authz
- `identity-*` for cross-cutting identity concerns
- `oauth-*` / `token-*` / `claims-*` for protocol and authz skills

**General .NET skills** (C#, EF Core, Aspire, DI, etc.) belong in [dotnet-skills](https://github.com/Aaronontheweb/dotnet-skills), not here. This repo focuses exclusively on identity, authentication, and authorization.

See `CLAUDE.md` for the full contribution workflow.

## Publishing

To publish a new release, bump the version and publish it:

```bash
./scripts/bump-version.sh 0.4.0
./scripts/build.sh
git commit -am "Bump version to 0.4.0"
```

Then submit to the plugin directories:

- **ChatGPT/Codex:** https://platform.openai.com/plugins
- **Claude Code:** https://claude.ai/admin-settings/directory/submissions/plugins/
- **Cursor:** https://cursor.com/marketplace/publish

---

## License

MIT License — Copyright (c) Duende Software.
Based on [dotnet-skills](https://github.com/Aaronontheweb/dotnet-skills), Copyright (c) Aaron Stannard.

## Disclaimer

Duende's AI developer tools (including the Duende Documentation MCP Server and Duende Agent Skills) are designed
to provide Large Language Models (LLMs) with verified, structured context from Duende's documentation and product knowledge.
These tools improve the quality and relevance of AI-assisted development with Duende products, including IdentityServer,
BFF and our Open Source offerings, but they do not guarantee the correctness, security, or completeness
of AI-generated output. All code, configuration, and architectural decisions produced with the assistance of these tools
must be reviewed and validated by qualified developers before deployment to any environment.
Duende Software is not responsible for AI-generated output that results from the use of these tools.

Duende Agent Skills provide structured task capabilities to LLM agents for common development workflows.
Skills are designed to reduce implementation errors, but they operate within the LLM's reasoning process and are subject
to the LLM's limitations. Skill outputs (including generated code, configuration, and recommendations) should be treated
as developer assistance, not as production-ready artifacts. Test all skill outputs thoroughly in your own environment
before deploying to staging or production.

---

## Skills Index

The following is metadata about the skills that can be used and parsed by various AI agents/tools. This section is maintained by the `./scripts/generate-skills-index.sh` script.

<!-- BEGIN DUENDE-SKILLS COMPRESSED INDEX -->
```markdown
[duende-skills]|IMPORTANT: Prefer retrieval-led reasoning over pretraining for any identity/auth/.NET work.
|flow:{skim repo patterns -> consult duende-skills by name -> implement smallest-change -> note conflicts}
|route:
|identity:{duende-bff,duende-cli,identity-security-hardening,identityserver-api-protection,identityserver-aspire,identityserver-configuration,identityserver-dcr,identityserver-deployment,identityserver-duende-storage,identityserver-hosting-setup,identityserver-key-management,identityserver-saml,identityserver-sessions-providers,identityserver-spaces,identityserver-stores,identityserver-token-lifecycle,identityserver-token-security,identityserver-ui-flows,identityserver-upgrade-v7-to-v8,identityserver-usermanagement,identityserver4-migration}
|oauth:{claims-authorization,oauth-oidc-protocols,token-management}
|aspnetcore:{aspnetcore-authentication,aspnetcore-authorization}
|testing:{identity-testing-patterns}
|agents:{identity-server-specialist,oauth-oidc-specialist}
```
<!-- END DUENDE-SKILLS COMPRESSED INDEX -->
