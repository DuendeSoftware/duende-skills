# MongoDB-backed `IClientStore` (IdentityServer v7)

On v7, store methods have **no `CancellationToken`** parameter, and `GetAllClientsAsync` does not exist (it's new in v8). Note: your csproj references 8.0.0 — make sure you actually reference `Duende.IdentityServer` 7.x, otherwise the interface signature won't match. Add `MongoDB.Driver`.

## Document model

```csharp
using MongoDB.Bson;
using MongoDB.Bson.Serialization.Attributes;

[BsonIgnoreExtraElements]
public sealed class MongoClientDocument
{
    [BsonId] public ObjectId Id { get; set; }
    public string ClientId { get; set; } = default!;
    public string? ClientName { get; set; }
    public bool Enabled { get; set; } = true;
    public List<string> AllowedGrantTypes { get; set; } = [];
    public List<string> ClientSecrets { get; set; } = [];   // stored already hashed (Sha256)
    public List<string> AllowedScopes { get; set; } = [];
    public List<string> RedirectUris { get; set; } = [];
    public List<string> PostLogoutRedirectUris { get; set; } = [];
    public List<string> AllowedCorsOrigins { get; set; } = [];
    public bool RequirePkce { get; set; } = true;
    public bool RequireClientSecret { get; set; } = true;
    public bool AllowOfflineAccess { get; set; }
    public int AccessTokenLifetime { get; set; } = 3600;
}
```

## Store

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Stores;
using MongoDB.Driver;

public sealed class MongoClientStore : IClientStore
{
    private readonly IMongoCollection<MongoClientDocument> _clients;

    public MongoClientStore(IMongoDatabase database)
        => _clients = database.GetCollection<MongoClientDocument>("clients");

    // v7 signature: no CancellationToken
    public async Task<Client?> FindClientByIdAsync(string clientId)
    {
        var doc = await _clients
            .Find(c => c.ClientId == clientId)
            .FirstOrDefaultAsync();

        return doc is null ? null : Map(doc);
    }

    private static Client Map(MongoClientDocument d) => new()
    {
        ClientId = d.ClientId,
        ClientName = d.ClientName,
        Enabled = d.Enabled,
        AllowedGrantTypes = d.AllowedGrantTypes,
        ClientSecrets = d.ClientSecrets.Select(s => new Secret(s)).ToList(),
        AllowedScopes = d.AllowedScopes,
        RedirectUris = d.RedirectUris,
        PostLogoutRedirectUris = d.PostLogoutRedirectUris,
        AllowedCorsOrigins = d.AllowedCorsOrigins,
        RequirePkce = d.RequirePkce,
        RequireClientSecret = d.RequireClientSecret,
        AllowOfflineAccess = d.AllowOfflineAccess,
        AccessTokenLifetime = d.AccessTokenLifetime
    };
}
```

## Registration with caching (5 minutes)

```csharp
using MongoDB.Driver;

builder.Services.AddSingleton<IMongoClient>(_ =>
    new MongoClient(builder.Configuration.GetConnectionString("Mongo")));
builder.Services.AddSingleton(sp =>
    sp.GetRequiredService<IMongoClient>().GetDatabase("identityserver"));

builder.Services.AddIdentityServer(options =>
    {
        options.Caching.ClientStoreExpiration = TimeSpan.FromMinutes(5);
    })
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryCaching()                       // required for the custom-store cache decorator
    .AddClientStore<MongoClientStore>()         // use the builder helper, not AddTransient
    .AddClientStoreCache<MongoClientStore>();   // wraps the store with the caching decorator
```

Notes: `AddInMemoryCaching()` is needed when you use `AddClientStoreCache<T>()` on a custom store. The cache is node-local — after editing a client in Mongo, changes appear after up to 5 minutes. Store secrets hashed, never plaintext. When you upgrade to v8, add the `CancellationToken ct = default` parameters and implement `GetAllClientsAsync`.
