# IdentityServer4 v3 → v4: scopes as top-level objects

Note: the `Config.cs` you attached already uses the v4 shape (`ApiScope` + `ApiResource.Scopes = { "api1" }`). Below is how v3 code maps to it, followed by the database part, which needs the most care.

## 1. Packages
```xml
<PackageReference Include="IdentityServer4" Version="4.1.2" />
<PackageReference Include="IdentityServer4.EntityFramework" Version="4.1.2" />
<PackageReference Include="IdentityServer4.AspNetIdentity" Version="4.1.2" />
```

## 2. Restructure the code
```csharp
// v3: scopes nested inside the ApiResource as Scope objects
new ApiResource("api1", "My API")
{
    Scopes = { new Scope("api1", "My API") }
};

// v4: scopes are standalone ApiScope objects
public static IEnumerable<ApiScope> ApiScopes => new List<ApiScope>
{
    new ApiScope("api1", "My API")
};

// ApiResource references scope *names* (many-to-many)
public static IEnumerable<ApiResource> ApiResources => new List<ApiResource>
{
    new ApiResource("api1", "My API")
    {
        Scopes = { "api1" }
    }
};
```
Register the scopes on their own:
```csharp
services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)        // new in v4 — without it, "invalid_scope"
    .AddInMemoryApiResources(Config.ApiResources)
    .AddInMemoryClients(Config.Clients);
```
Notes:
- The `Scope` type no longer exists. Move per-scope `UserClaims`, `Required`, `Emphasize` and so on onto `ApiScope`.
- An `ApiResource` is now optional. It only controls the `aud` claim and API-level secrets for introspection. In v4, `aud` is not emitted unless an ApiResource references the scope, or you set `EmitStaticAudienceClaim = true`.

Other v4 API changes you're likely to hit in the UI or services:
- `HttpContext.SignInAsync(sub, name, props)` → `SignInAsync(new IdentityServerUser(sub) { DisplayName = name }, props)`
- `request.ClientId` → `request.Client.ClientId`; `ScopesRequested` → `ValidatedResources.RawScopeValues`
- `IsPkceClientAsync` → `context.IsNativeClient()`
- `ConsentResponse.ScopesConsented` → `ScopesValuesConsented`
- `GetAllUserConsentsAsync` → `GetAllUserGrantsAsync`
- The `ProcessLoginCallbackFor*` methods → `ProcessLoginCallback`

## 3. Database migration
**PersistedGrantDbContext**: a normal migration is fine. It adds `ConsumedTime`, `Description` and `SessionId`.
```bash
dotnet ef migrations add Grants_v4 -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef database update -c PersistedGrantDbContext
```

**ConfigurationDbContext**: **don't apply the auto-generated migration as is.** It drops and recreates tables, which **loses data**. The schema renames:
- `ApiClaims` → `ApiResourceClaims`, `ApiProperties` → `ApiResourceProperties`, `ApiSecrets` → `ApiResourceSecrets`
- `IdentityClaims` → `IdentityResourceClaims`, `IdentityProperties` → `IdentityResourceProperties`
- `ApiScopes` becomes a standalone table, and a new `ApiResourceScopes` join table links resources and scopes.

Steps:
1. `dotnet ef migrations add Config_v4 -c ConfigurationDbContext -o Migrations/ConfigurationDb`
2. Edit the migration. After the new tables are created and **before** the old ones are dropped, run a delta SQL script that copies the data. For example:
```csharp
protected override void Up(MigrationBuilder migrationBuilder)
{
    // ... CreateTable(ApiResourceClaims / ApiResourceScopes / ...) generated code ...
    migrationBuilder.Sql(@"
        INSERT INTO ApiResourceClaims (Id, ApiResourceId, Type)
            SELECT Id, ApiResourceId, Type FROM ApiClaims;
        INSERT INTO ApiResourceScopes (ApiResourceId, Scope)
            SELECT ApiResourceId, Name FROM ApiScopes;
        -- same for properties, secrets, identity claims/properties, scope claims
    ");
    // ... then generated DropTable(...) calls ...
}
```
3. Back up the database, then run `dotnet ef database update -c ConfigurationDbContext`.

Duende's reference project [UpgradeSample-IdentityServer4-v3](https://github.com/DuendeSoftware/UpgradeSample-IdentityServer4-v3) has a complete, tested delta script. Use it instead of writing your own.

## 4. Then on to Duende
Once you're on v4, do stage 2: Duende packages and namespaces, `net10.0`, and another EF migration to the Duende v8 schema.
