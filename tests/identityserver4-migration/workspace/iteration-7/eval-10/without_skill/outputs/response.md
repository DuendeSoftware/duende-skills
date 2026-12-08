# Migration checklist: IdentityServer4 v4.x → Duende IdentityServer v7

Order matters: platform first, then code, then data, then deployment.

### 0. Prepare
1. Inventory: clients, resources, custom services (`IProfileService`, validators, stores), external providers, UI, signing keys, Data Protection setup, token lifetimes.
2. Back up the database. Set up a staging env with a copy of prod data.
3. Get a Duende license key.

### 1. Upgrade target framework
4. `netcoreapp3.1` → `net8.0`. Optionally go 3.1→6→8 step by step if you have many other dependencies.
5. Update EF Core to 8.x and other Microsoft packages; fix breaking changes (e.g. EF Core 6+ query behaviour, nullable).

### 2. Swap packages
6. `IdentityServer4.EntityFramework` → `Duende.IdentityServer.EntityFramework` 7.x
7. `IdentityServer4.AspNetIdentity` → `Duende.IdentityServer.AspNetIdentity` 7.x
8. `Microsoft.AspNetCore.Identity.EntityFrameworkCore` → 8.x
9. `IdentityModel` → latest (or `Duende.IdentityModel`).

### 3. Namespaces
10. `IdentityServer4` → `Duende.IdentityServer` in all `.cs` and `.cshtml` (incl. `_ViewImports.cshtml`).

### 4. Hosting/Startup
11. Optionally move to minimal hosting (`WebApplication.CreateBuilder`).
12. Set `options.LicenseKey`.
13. Middleware order: `UseForwardedHeaders` → `UseStaticFiles` → `UseRouting` → `UseIdentityServer` → `UseAuthorization` → map endpoints.
14. ASP.NET Identity: `AddIdentity<ApplicationUser, IdentityRole>()` **before** `AddIdentityServer()...AddAspNetIdentity<ApplicationUser>()`.

### 5. Signing keys and Data Protection
15. Replace `AddDeveloperSigningCredential()` with automatic key management (stored in `Keys` table) or a managed certificate.
16. Publish the old key with `AddValidationKey(...)` during transition so existing tokens stay valid.
17. Configure Data Protection: persisted, shared key ring, explicit `SetApplicationName` (use the same as before so existing protected data remains readable).

### 6. Database
18. Add EF migrations:
```bash
dotnet ef migrations add Duende_v7 -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef migrations add Duende_v7 -c ConfigurationDbContext -o Migrations/ConfigurationDb
```
19. Review: new `Keys`, `ServerSideSessions`, `PushedAuthorizationRequests`, `IdentityProviders` tables; new `Clients` columns (CIBA, DPoP, PAR, `CoordinateLifetimeWithUserSession`, `InitiateLoginUri`, `RequireRequestObject`); `PersistedGrants` gets `Id` PK + `ConsumedTime`; longer column lengths. Clean duplicates before new unique indexes.
20. ASP.NET Identity schema: check for changes between Identity 3.1 and 8 (usually none for v2 schema).
21. Apply in staging (idempotent scripts), then production.

### 7. UI
22. Replace the IS4 Quickstart UI with the Duende template UI (`dotnet new isui` / Razor Pages from `Duende.Templates`), or port your customised controllers (namespace changes; `IIdentityServerInteractionService`, `IEventService` APIs largely the same; logout/consent models changed slightly).

### 8. Reverse proxy
23. Configure forwarded headers:
```csharp
builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto | ForwardedHeaders.XForwardedHost;
    o.KnownNetworks.Clear(); o.KnownProxies.Clear(); // or add your proxy IPs
});
app.UseForwardedHeaders(); // first in pipeline
```
24. Verify the issuer in discovery matches what clients expect (scheme/host/path). Consider setting `options.IssuerUri` explicitly if it must not vary.
25. Data Protection key ring and signing keys must be shared across all instances behind the load balancer.

### 9. Custom code
26. Recompile custom `IProfileService`, `IResourceOwnerPasswordValidator`, `IExtensionGrantValidator`, stores; fix signature changes (e.g. `CancellationToken`/new members on store interfaces, `IUserSession` additions).
27. Review new defaults (e.g. `EmitStaticAudienceClaim`, `RequirePkce`, cookie SameSite, `KeyManagement`).

### 10. Test & deploy
28. Test all flows: client credentials, code+PKCE, refresh, logout (front/back channel), external login, introspection.
29. Verify existing refresh tokens and consent still work after the DB migration.
30. Deploy: DB migration → app → monitor logs (license, key management, Data Protection errors). Have a rollback plan (DB backup).
31. Afterwards, remove the legacy validation key once old tokens expire, and consider new features (server-side sessions, PAR, DPoP).
