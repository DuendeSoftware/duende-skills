# MongoDB-backed IClientStore (IdentityServer v7)

Add the package: `dotnet add package MongoDB.Driver`. Also note that your csproj references 8.0.0; for v7 use `Duende.IdentityServer` 7.x.

## Document model

```csharp
using MongoDB.Bson;
using MongoDB.Bson.Serialization.Attributes;

[BsonIgnoreExtraElements]
public class ClientDocument
{
    [BsonId] public ObjectId Id { get; set; }
    public string ClientId { get; set; } = default!;
    public string? ClientName { get; set; }
    public bool Enabled { get; set; } = true;
    public List<string> AllowedGrantTypes { get; set; } = [];
    public List<string> ClientSecrets { get; set; } = []; // stored already hashed (Sha256)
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

public class MongoClientStore : IClientStore
{
    private readonly IMongoCollection<ClientDocument> _clients;

    public MongoClientStore(IMongoDatabase database)
    {
        _clients = database.GetCollection<ClientDocument>("clients");
    }

    public async Task<Client?> FindClientByIdAsync(string clientId)
    {
        var doc = await _clients
            .Find(c => c.ClientId == clientId)
            .FirstOrDefaultAsync();

        return doc is null ? null : Map(doc);
    }

    private static Client Map(ClientDocument d) => new()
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

## Registration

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
    .AddClientStoreCache<MongoClientStore>()   // registers the store wrapped in CachingClientStore
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryIdentityResources(Config.IdentityResources);

// Required for the caching decorators
builder.Services.AddDistributedMemoryCache(); // or rely on the default in-memory ICache<T>
```

`AddClientStoreCache<T>()` registers `T` and decorates it with `CachingClientStore<T>`. That uses `ICache<Client>`, which is in-memory by default and expires after `Caching.ClientStoreExpiration`. Also consider adding an index on `ClientId` in the `clients` collection, ideally unique.
