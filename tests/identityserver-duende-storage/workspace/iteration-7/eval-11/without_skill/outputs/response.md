# NotSupportedException from IClientAdmin with EF Core stores

The admin interfaces, such as `IClientAdmin`, appear to belong to the newer Duende Storage stack. The EF Core configuration store implements only the read-side store interfaces (`IClientStore`, `IResourceStore`), so admin write operations aren't supported there, hence the `NotSupportedException`. Either:
- migrate to the storage that implements the admin API, or
- with EF Core, write through `ConfigurationDbContext` directly.

## Rotating a client secret (EF Core)
```csharp
var client = await db.Clients.Include(c => c.ClientSecrets).SingleAsync(c => c.ClientId == "web");
// 1. add the new secret (keep the old one valid during the overlap)
client.ClientSecrets.Add(new ClientSecret { Value = newSecret.Sha256(), Type = "SharedSecret",
    Created = DateTime.UtcNow, Description = "rotated 2026-12" });
// 2. let the old one expire
foreach (var s in client.ClientSecrets.Where(s => s.Description != "rotated 2026-12"))
    s.Expiration = DateTime.UtcNow.AddDays(7);
await db.SaveChangesAsync();
```
Deploy the new secret to the client app, then remove the old one after the overlap.

## Updating an API scope
```csharp
var scope = await db.ApiScopes.Include(s => s.UserClaims).SingleAsync(s => s.Name == "api1");
scope.DisplayName = "My API (v2)";
scope.UserClaims.Add(new ApiScopeClaim { Type = "role" });
scope.Updated = DateTime.UtcNow;
await db.SaveChangesAsync();
```
If you use caching (`AddConfigurationStoreCache`), expect a delay until the cache expires. With an admin API, the flow is similar: get the client, add the secret, set an expiration on the old one, update, and do the same for the scope. Pass the concurrency version if the API has one.
