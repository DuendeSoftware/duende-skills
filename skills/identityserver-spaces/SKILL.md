---
name: identityserver-spaces
description: "IdentityServer Spaces (Multi-Tenancy add-on, IdentityServer 8.1) for multi-tenancy: isolated configuration and operational data per space using Duende Storage pools, AddSpaces setup, ISpaceAdmin (create/update/delete/undelete/purge), origin/path space resolution, ISpaceContextAccessor/ISpaceStore, cookies and Data Protection per space, FallbackToDefault, IssuerUri constraints, what Spaces do not isolate, and how Spaces differ from Multi-Issuer and tenant acr_values hints."
invocable: false
---

# IdentityServer Spaces

## When to Use This Skill

- Hosting multiple isolated security domains (SaaS tenants, regions, business units) in one IdentityServer deployment
- Installing/configuring `Duende.Spaces`, creating spaces with `ISpaceAdmin`, choosing origin vs path matching
- Deciding between Spaces, Multi-Issuer and the `tenant:` acr hint
- Reviewing what Spaces do and do not isolate
- Updating, soft-deleting, undeleting or purging spaces; reading/setting the current space; cookies and Data Protection per space

## Core Principles

- A **space** is an isolated IdentityServer environment inside one deployment: own configuration + operational data (own clients, resources, grants, sessions, issuer), same process/code/database infrastructure. **Part of the licensed Multi-Tenancy add-on** (introduced in IdentityServer 8.1, no longer called preview; all spaces in one deployment count as one deployment, each active space counts toward the space entitlement as a soft check).
- Built on **Duende Storage** pools: each space maps to a storage pool (numeric pool ID) in the same database. The **default space uses data pool `0`**; configured spaces normally use positive IDs. A separate reserved **management pool** stores space definitions (match rules + assigned pool); normal requests never use it as data pool. Spaces require Duende Storage (see `identityserver-duende-storage`). **The EF Core configuration/operational stores are not space-aware: registering them with `AddSpaces` fails at startup with `OptionsValidationException`.** With in-memory operational stores (no `AddOperationalStorage()`), data is partitioned per space too.
- IdentityServer resolves the space at the start of each request and routes all store operations to that pool.
- Docs (v8.1): [overview](https://docs.duendesoftware.com/identityserver/spaces/), [getting started](https://docs.duendesoftware.com/identityserver/spaces/getting-started/), [manage spaces](https://docs.duendesoftware.com/identityserver/spaces/manage-spaces/), [space context](https://docs.duendesoftware.com/identityserver/spaces/space-context/), [cookies](https://docs.duendesoftware.com/identityserver/spaces/cookies/), [data protection](https://docs.duendesoftware.com/identityserver/spaces/data-protection/)

## Spaces vs Multi-Issuer vs Tenant Hint

| | Multi-Issuer | Tenant hint (`acr_values=tenant:x`) | Spaces |
|---|---|---|---|
| What | `iss` varies by host (built in, no add-on) | Client-supplied login hint | Isolated config + operational data per tenant |
| Selected by | Request host | Client, per authorize request | Server, from origin/path |
| Trust | - | Untrusted | Validated against configured match patterns |
| Data isolation | None | None | Yes |
| Issuer | Per host | Shared | One per space |

A client **cannot** select a space via `acr_values`. To target a space, set the client authority to the space's base URL (= its issuer), e.g. `https://acme.example.com` (origin) or `https://login.example.com/t/acme` (path). Inside a space the tenant hint still works for sub-tenants; prefer `ISpaceContextAccessor` over trusting a hint when the space already identifies the tenant.

## Setup

```bash
dotnet add package Duende.IdentityServer
dotnet add package Duende.Storage.Sqlite
```

`Duende.IdentityServer` includes Spaces (no separate `Duende.Spaces` package).

```csharp
// Program.cs
builder.Services
    .AddIdentityServer()
    .AddServerSideSessions()
    .AddStorage(storage => storage.AddSqlite(o => o.ConnectionString = connectionString))
    .AddConfigurationStorage()
    .AddOperationalStorage()
    .AddSpaces(options =>               // extension on IIdentityServerBuilder
    {
        options.SpacePathPrefix = "/t";        // default, must be lowercase
        options.FallbackToDefault = false;     // default
    });
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedHost | ForwardedHeaders.XForwardedProto;
    options.KnownProxies.Add(IPAddress.Parse("203.0.113.42"));
    options.ForwardLimit = 1;
});

var app = builder.Build();
await app.Services.GetRequiredService<IStorageInstanceSchema>().MigrateAsync(CancellationToken.None); // dev only; in production migrate as a deployment step

app.UseForwardedHeaders();   // BEFORE space resolution: resolver must see public scheme/host
app.UseSpaceResolution();    // BEFORE UseRouting AND BEFORE UseIdentityServer: path matches rewrite PathBase/Path; resolution is by origin/path only (never acr_values) and runs before routing
app.UseRouting();
app.UseIdentityServer();     // must come after UseSpaceResolution() or the space path isn't applied
```

Middleware placed after `UseSpaceResolution` can use `ISpaceContextAccessor.GetSpaceId()`. `UseSpaceResolution()` must also precede `UseIdentityServer()` (cookie paths depend on it). With multiple storage instances `AddSpaces(...)` maps the `spaces` category (`AddSpaces(instanceId, ...)`).

## Creating Spaces

Use `ISpaceAdmin` from a trusted provisioning/admin path. Make it **idempotent**: query by name first, run from one deployment process (avoid query/create races).

```csharp
var spaces = app.Services.GetRequiredService<ISpaceAdmin>();
var existing = await spaces.QueryAsync(
    QueryRequest.Create<SpaceFilter, SpaceSortField>(new SpaceFilter { Name = "Acme" }), ct);

if (!existing.Results.Any(s => string.Equals(s.Name, "Acme", StringComparison.Ordinal)))
{
    var result = await spaces.CreateAsync(new CreateSpace
    {
        Name = "Acme",
        MatchPatterns = [ new SpaceMatchPattern { Origin = "https://login.example.com", Path = "/acme" } ]
    }, ct);
    if (!result.IsSuccess) throw new InvalidOperationException($"Could not create the Acme space: {result.Errors}");
}
```

This space requires **both** origin and path to match: `https://login.example.com/t/acme/.well-known/openid-configuration` resolves to Acme's pool.

Match patterns must be **lowercase**: path = `/` + one segment of `a-z`, digits, hyphens; origin = `http(s)://` + lowercase host (+ non-default port), no trailing slash, punycode for IDN. `ISpaceAdmin` rejects violations (`validation_failed`); `/t/Contoso` is a 404, not resolved to `/t/contoso`.

### Managing Spaces (`ISpaceAdmin`)

Docs: [manage spaces](https://docs.duendesoftware.com/identityserver/spaces/manage-spaces/). Authorize and audit all of this as security-boundary changes.
- **Update**: `var cur = await admin.GetAsync(id, ct); var u = cur.Item.ToUpdate(); u.Enabled = false; await admin.UpdateAsync(id, u, cur.Version, ct);` (name, enabled, match patterns, extended properties; `version_conflict` on stale version). **A space's pool can't change after creation** (`UpdateSpace` has no `PoolId`; `CreateSpace` has an optional `PoolId`).
- **Delete** = soft delete (pool data blocked but retained; match patterns and pool stay reserved; idempotent). **`UndeleteAsync`** restores space and rules; can fail (space stays deleted) on conflicts with other spaces (`eav_conflict`, `validation_failed`) or `version_conflict`.
- **`PurgeAsync`** permanently removes a *deleted* space (its pool in every storage instance, then the record, releasing match patterns). Irreversible; `purge_incomplete` means the record is kept: retry. Other failure codes in the manage-spaces docs.

## Resolving Requests

Match by **origin** (dedicated host; include scheme and non-default port), **path segment** (shared host; default `/t` prefix: `/acme` → `/t/acme`, middleware moves it into `PathBase`), or **both**. Origin claims take precedence so a path can't route a request away from a space that owns the host.

- Requests with the space prefix but no matching space → `404`. Other unmatched requests → `404` too, unless `FallbackToDefault = true` (serves the default space). Only enable fallback if that's an intentional isolation decision; strict 404 is safer.
- Only accept forwarded headers from known proxies: an untrusted forwarded host/proto can select a different security boundary.
- Never trust a client-supplied space identifier without the resolution middleware validating it against a configured match pattern. Authorize admins per space.

## Issuer

Spaces rely on issuer inference from request origin + path base, which gives each space its own `iss`. **Leave `IdentityServerOptions.IssuerUri` unset**: a fixed value makes every space return the same `issuer`/`iss` (data and discovery endpoints still differ). **The host fails to start when Spaces is registered and `IssuerUri` is set**, unless you deliberately opt in with `SpacesOptions.AllowSharedIssuerUri = true` (default `false`). Same rule for Multi-Issuer.

**Signing keys**: static credentials (`AddSigningCredential`/`AddDeveloperSigningCredential`) and automatic key management with the file-system key store (default without `AddOperationalStorage()`) are shared across spaces (startup warning); automatic key management with `AddOperationalStorage()` stores keys per space; a custom `ISigningKeyStore` must partition by space itself (Default space when none). Shared keys + distinct issuers is a valid trade-off, but **shared signing credentials reduce cryptographic separation between spaces**: a token signed in one space verifies against another space's keys (only `iss`/`aud` differ). Use per-space keys (`AddOperationalStorage()`) when separation matters.

## UI and Application Services

Login/consent/logout/error pages are shared and run within the resolved space (reading that space's stores). No per-space UI/branding: inject `ISpaceContextAccessor` into scoped UI services, read `SpaceId`, and load your own space settings. User databases and other services are **not** space-aware unless they use the shared `IStorageFactory`.

**Duende User Management** uses the same storage factory: profiles, authenticators, roles and groups are stored per space by default. For a shared global user directory use a deliberately separate architecture (no opt-out switch for only User Management).

## What Spaces Do NOT Isolate

Spaces isolate persisted data, Data Protection, `HybridCache` (via `IHybridCacheFactory`) and cookies. Review separately: signing credentials (see Issuer), external caches, telemetry, rate limits, custom services, email delivery, user databases not using `IStorageFactory`. If users must be shared across spaces, either scope the shared user DB explicitly by `SpaceId`, or use a deliberately separate architecture (separate deployments/databases per tenant group) instead of Spaces.

## Cookies In Spaces

Docs: [cookies](https://docs.duendesoftware.com/identityserver/spaces/cookies/). In path-based spaces IdentityServer sets cookie `Path` to base path (hosting `PathBase` + space path): session, external, message and check-session cookies. Origin-only spaces use the hosting `PathBase` (or `/`). Requires `UseSpaceResolution()` before `UseIdentityServer()`. IdentityServer wraps `options.Cookie`, overriding only `Path` (a `Path` you set is ignored; assigning a new `CookieBuilder` afterwards loses the wrapping). **A `__Host-` cookie name throws `InvalidOperationException`** whenever the resolved path isn't `/` (any path-based space, or any non-empty hosting `PathBase`): use `__Secure-`. Existing `Path=/` cookies aren't migrated or removed. Path scoping isn't a security boundary: don't host untrusted apps on the same host.

## Data Protection In Spaces

Docs: [data protection](https://docs.duendesoftware.com/identityserver/spaces/data-protection/). `SpacesOptions.PartitionDataProtection` (default `true`) wraps the non-keyed `IDataProtectionProvider`: purpose chain `space`, space ID, then yours, so values from one space can't be unprotected in another. Register your own provider **before** `AddSpaces` (singleton; scoped throws; `UseSpaceResolution()` validates at startup). Use `GetUnpartitioned()` for data every space or non-Spaces app must read (IdentityServer does this for signing keys). Decorators must implement `IUnpartitionedDataProtectionSource` and forward `GetUnpartitioned()`. Protecting with no resolved space throws; background work calls `ISpaceContextAccessor.SetSpace(...)`. The Default space retries a failed unprotect with the unpartitioned chain (read-only fallback; metric details in the data-protection docs). **Don't turn partitioning off after deployment**: data protected while on becomes unreadable (users signed out, grants invalid, TOTP authenticator users can't sign in); turn it back on to recover.

## Current Space (`ISpaceContextAccessor`, `ISpaceStore`)

Docs: [space context](https://docs.duendesoftware.com/identityserver/spaces/space-context/) (namespace `Duende.Spaces`). `GetSpaceId()` (throws if none), `IsSpaceIdConfigured()`, `GetSpaceIdOrDefault()` (`SpaceId.Default`). `using (accessor.SetSpace(spaceId)) { ... }` runs code (background jobs) in a space; dispose scopes in reverse order; no validation that the space exists/is enabled; choosing a space from request data is a security decision. Middleware placed before `UseSpaceResolution()` that calls `SetSpace` makes resolution skip. `ISpaceStore` (`TryGetSpace(SpaceId, ct)`, `TryResolveSpace`, `TryGetSpaceByPoolId`) returns `null` when a space is disabled/deleted and is cached (other nodes may see changes up to ~30s late); full API and cache options in the space-context docs.

## Multiple Storage Instances

Spaces management data and every space's pool live in the default Duende Storage instance unless categories are mapped elsewhere; with multiple instances a category resolves to its instance first, then to the space's pool in that instance's database. See `identityserver-duende-storage`.

## High Availability

Every instance must resolve the same issuer per host/space: keep proxy host names and path bases stable (see `identityserver-deployment`).

## Common Pitfalls

1. ❌ Setting `IssuerUri` → ✅ leave unset.
2. ❌ `UseSpaceResolution()` after `UseRouting()` or before `UseForwardedHeaders()` → ✅ forwarded headers → space resolution → routing.
3. ❌ `FallbackToDefault = true` by default → ✅ keep strict 404 unless intentional.
4. ❌ Trusting forwarded headers from any source → ✅ `KnownProxies`/`KnownNetworks`.
5. ❌ Assuming shared signing keys/external caches are per-space → ✅ review explicitly.
6. ❌ Using `acr_values=tenant:` to select a space → ✅ set authority to the space URL.
7. ❌ Non-idempotent provisioning from several instances → ✅ query-then-create from one process.
8. ❌ `__Host-` cookie names or EF Core stores with Spaces → ✅ `__Secure-`; Duende Storage adapters.
9. ❌ Disabling `PartitionDataProtection` after go-live → ✅ keep it on.
10. ❌ Upper-case match patterns → ✅ lowercase only.

## References

- [Spaces docs](https://docs.duendesoftware.com/identityserver/spaces/) (v8.1): getting started, managing spaces, space context, cookies, data protection

## Related Skills

- `identityserver-duende-storage` — required storage layer and pools
- `identityserver-ui-flows` — tenant hints, login/logout pages
- `identityserver-deployment` — proxies, forwarded headers, HA
- `identityserver-usermanagement` — per-space user data
- `identityserver-configuration` — Multi-Issuer / issuer options
