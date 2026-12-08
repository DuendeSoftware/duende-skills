# Analyzing your IdentityServer4 setup before migrating

There's no official one-click "migration analyzer" built into IdentityServer4. Practical ways to get an assessment:

1. **Tooling**
   - **.NET Upgrade Assistant** (`dotnet tool install -g upgrade-assistant`; `upgrade-assistant analyze`) — analyzes the project for target framework and package upgrades (netcoreapp3.1 → net8.0), outdated packages, and API incompatibilities. It doesn't know about IdentityServer-specific changes.
   - `dotnet list package --outdated` / `--deprecated` — flags IdentityServer4 packages as deprecated.
   - Duende provides migration documentation and sometimes tooling/samples (check docs.duendesoftware.com "Upgrading → IdentityServer4"); Duende support can review your setup if you're a customer.
   - An AI assistant (or a script) can scan your code for IdentityServer4 usage.

2. **Do the analysis yourself (what to look for)** — from your files:
   - **Framework**: `netcoreapp3.1` (out of support) → must move to `net8.0`.
   - **Packages**: `IdentityServer4.EntityFramework 4.1.2` → `Duende.IdentityServer.EntityFramework 7.x`; EF Core 3.1.15 → 8.x.
   - **Signing**: `AddDeveloperSigningCredential()` — not for production; move to automatic key management or a certificate; plan key rollover with `AddValidationKey`.
   - **Stores**: EF configuration + operational stores on SQL Server → need new EF migrations (Keys, ServerSideSessions, PushedAuthorizationRequests, IdentityProviders, new client columns, PersistedGrants PK change).
   - **Hosting**: Startup/Program model → optionally minimal hosting.
   - **Missing**: no `AddControllersWithViews`, no `UseStaticFiles`, no Data Protection configuration, no license key, connection string hard-coded (move to configuration), no token cleanup.
   - **Namespaces**: all `IdentityServer4.*` usings.
   - **UI**: Quickstart UI → Duende templates.

3. **What a good analysis report gives you**
   - Current vs target versions (framework, packages).
   - List of breaking changes that affect you, with code locations.
   - Database schema diff and migration risk (data loss, downtime).
   - Signing key / Data Protection continuity risks (tokens/grants invalidated).
   - Hosting concerns (issuer URI, reverse proxy, multi-instance).
   - Licensing needs (edition based on features, client count).
   - An ordered step list and effort estimate.

Running the app with verbose logging and capturing the discovery document (`/.well-known/openid-configuration`) and JWKS before migrating is also useful as a baseline to compare against afterwards.
