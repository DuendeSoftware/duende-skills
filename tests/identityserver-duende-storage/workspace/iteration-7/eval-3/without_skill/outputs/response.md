# Creating scopes, resources and clients programmatically

I don't know the exact Duende Storage admin API, so this uses the EF Core configuration store (`ConfigurationDbContext`). The same pattern applies to any admin API that has create and update methods.

```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Duende.IdentityServer.EntityFramework.Mappers;
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

public class ConfigAdmin(ConfigurationDbContext db)
{
    public async Task SeedAsync()
    {
        db.ApiScopes.Add(new ApiScope("invoices.read", "Read invoices").ToEntity());
        db.ApiResources.Add(new ApiResource("invoices", "Invoice API")
        {
            Scopes = { "invoices.read" },
            ApiSecrets = { new Secret("api-secret".Sha256()) }
        }.ToEntity());
        db.Clients.Add(new Client
        {
            ClientId = "invoice-worker",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret("worker-secret".Sha256()) },
            AllowedScopes = { "invoices.read" }
        }.ToEntity());
        await db.SaveChangesAsync();
    }
}
```

## Updating safely when two admins edit at once (optimistic concurrency)
Add a concurrency token, for example a row version or an `Updated` timestamp used as the token, and handle the conflict:
```csharp
public async Task<bool> UpdateScopeAsync(string name, string newDisplayName, DateTime? expectedUpdated)
{
    var scope = await db.ApiScopes.SingleAsync(s => s.Name == name);
    db.Entry(scope).Property(s => s.Updated).OriginalValue = expectedUpdated;
    scope.DisplayName = newDisplayName;
    scope.Updated = DateTime.UtcNow;
    try { await db.SaveChangesAsync(); return true; }
    catch (DbUpdateConcurrencyException) { return false; } // reload, show the diff to the admin, retry
}
```
Configure `Updated` as a concurrency token, for example `.Property(x => x.Updated).IsConcurrencyToken()` in a derived context. The UI should send back the version it read. If the update fails, tell the admin and don't silently overwrite. If Duende Storage's admin API takes a version or ETag on update, pass the value you read the same way.
