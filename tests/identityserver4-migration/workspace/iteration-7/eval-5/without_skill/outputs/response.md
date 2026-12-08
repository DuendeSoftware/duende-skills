# IdentityServer4 v3 → v4: scopes as top-level objects

In v3 a scope lived inside its API resource (`new ApiResource { Scopes = { new Scope("api1") } }`). In v4, `ApiScope` is a standalone type registered with `AddInMemoryApiScopes`, and `ApiResource.Scopes` is just a list of scope **names**.

## v3 (before)
```csharp
new ApiResource("api1", "My API")
{
    Scopes = { new Scope("api1", "My API"), new Scope("api1.read") }
}
```

## v4 (after)
Your Config.cs already has the v4 shape:
```csharp
public static IEnumerable<ApiScope> ApiScopes => new List<ApiScope>
{
    new ApiScope("api1", "My API")
};

public static IEnumerable<ApiResource> ApiResources => new List<ApiResource>
{
    new ApiResource("api1", "My API") { Scopes = { "api1" } }
};
```
Registration:
```csharp
services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryApiResources(Config.ApiResources)
    .AddInMemoryClients(Config.Clients);
```
Other v4 changes:
- `ApiResource` no longer emits an `aud` claim unless a resource is requested; set `options.EmitStaticAudienceClaim = true` if APIs expect `aud = issuer/resources`.
- Scope `Required`, `Emphasize`, `ShowInDiscoveryDocument`, `UserClaims` move to `ApiScope`.
- `ApiResource.ApiSecrets`, `UserClaims` stay on the resource.
- If you only need scopes (no audience), you can drop ApiResources entirely.

## Database migration (EF stores)
The v3→v4 schema change is big: `ApiScopes` becomes a top-level table, `ApiResourceScopes` joins resources to scope names, and several tables are renamed (`ApiClaims`→`ApiResourceClaims`, `ApiProperties`→`ApiResourceProperties`, `ApiSecrets`→`ApiResourceSecrets`, `IdentityClaims`→`IdentityResourceClaims`, `IdentityProperties`→`IdentityResourceProperties`, `ApiScopeClaims` now keyed by ScopeId of top-level scope). A plain `dotnet ef migrations add` will drop and recreate tables and **lose data**.

Recommended approach:
1. Back up the database.
2. Add the migration for `ConfigurationDbContext` and `PersistedGrantDbContext` (the latter gets small changes: `PersistedGrants.SessionId`, `Description`, `ConsumedTime`; DeviceCodes similar).
3. Hand-edit the configuration migration to use `RenameTable`/`RenameColumn` and SQL data copying, e.g.:
```csharp
migrationBuilder.RenameTable(name: "ApiClaims", newName: "ApiResourceClaims");
migrationBuilder.RenameTable(name: "ApiProperties", newName: "ApiResourceProperties");
migrationBuilder.RenameTable(name: "ApiSecrets", newName: "ApiResourceSecrets");
migrationBuilder.RenameTable(name: "IdentityClaims", newName: "IdentityResourceClaims");
migrationBuilder.RenameTable(name: "IdentityProperties", newName: "IdentityResourceProperties");

// create ApiResourceScopes, then copy:
migrationBuilder.Sql(@"INSERT INTO ApiResourceScopes (Scope, ApiResourceId)
                       SELECT Name, ApiResourceId FROM ApiScopes");
// ApiScopes: drop ApiResourceId FK, add Enabled etc.
```
   The IdentityServer4 team published a sample SQL migration script (IdentityServer4 repo "migrations/UpgradeSample") showing exactly this; using that as a template is the safest route.
4. Alternatively, export config with v3, create a fresh v4 schema, and re-seed configuration (simplest when config is small; grants can be dropped if acceptable).
5. Test on a copy of production data.

After reaching v4, moving on to Duende IdentityServer is a much smaller step.
