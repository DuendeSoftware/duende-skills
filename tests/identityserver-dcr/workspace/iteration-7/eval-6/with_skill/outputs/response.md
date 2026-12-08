# Custom MongoDB `IClientConfigurationStore`

## The interface

```csharp
namespace Duende.IdentityServer.Configuration.Models; // (Duende.IdentityServer.Configuration package)

public interface IClientConfigurationStore
{
    Task AddAsync(Client client);
    Task<Client?> FindByClientIdAsync(string clientId);
    Task UpdateAsync(Client client);
    Task DeleteAsync(string clientId);
}
```

DCR calls `AddAsync` after a registration is validated/processed. Note IdentityServer itself reads clients through `IClientStore`, so you also need a Mongo-backed `IClientStore` reading the same collection — otherwise registered clients can't log in.

## Skeleton implementation

```bash
dotnet add package Duende.IdentityServer.Configuration
dotnet add package MongoDB.Driver
```

```csharp
using Duende.IdentityServer.Configuration;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Stores;
using MongoDB.Driver;

public class MongoClientConfigurationStore : IClientConfigurationStore
{
    private readonly IMongoCollection<Client> _clients;
    private readonly ILogger<MongoClientConfigurationStore> _logger;

    public MongoClientConfigurationStore(IMongoDatabase db, ILogger<MongoClientConfigurationStore> logger)
    {
        _clients = db.GetCollection<Client>("clients");
        _logger = logger;
    }

    public async Task AddAsync(Client client)
    {
        // Secrets arrive already hashed by DCR processing; never store plaintext.
        await _clients.InsertOneAsync(client);
        _logger.LogInformation("Registered dynamic client {ClientId}", client.ClientId);
    }

    public async Task<Client?> FindByClientIdAsync(string clientId) =>
        await _clients.Find(c => c.ClientId == clientId).FirstOrDefaultAsync();

    public async Task UpdateAsync(Client client)
    {
        var result = await _clients.ReplaceOneAsync(c => c.ClientId == client.ClientId, client);
        if (result.MatchedCount == 0)
            throw new InvalidOperationException($"Client {client.ClientId} not found");
    }

    public async Task DeleteAsync(string clientId) =>
        await _clients.DeleteOneAsync(c => c.ClientId == clientId);
}

// IdentityServer reads clients from the same collection
public class MongoClientStore : IClientStore
{
    private readonly IMongoCollection<Client> _clients;
    public MongoClientStore(IMongoDatabase db) => _clients = db.GetCollection<Client>("clients");

    public async Task<Client?> FindClientByIdAsync(string clientId) =>
        await _clients.Find(c => c.ClientId == clientId).FirstOrDefaultAsync();
}
```

In practice, map `Client` to your own document class (with `BsonId`, `BsonClassMap` / ignore extra elements) rather than serializing the Duende model directly, and create a unique index on `ClientId`:

```csharp
await clients.Indexes.CreateOneAsync(new CreateIndexModel<Client>(
    Builders<Client>.IndexKeys.Ascending(c => c.ClientId),
    new CreateIndexOptions { Unique = true }));
```

## Registration

```csharp
builder.Services.AddSingleton<IMongoClient>(_ =>
    new MongoClient(builder.Configuration.GetConnectionString("Mongo")));
builder.Services.AddSingleton(sp =>
    sp.GetRequiredService<IMongoClient>().GetDatabase("identityserver"));

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddClientStore<MongoClientStore>();   // replaces AddInMemoryClients (seed static clients into Mongo)

builder.Services.AddIdentityServerConfiguration();
builder.Services.AddTransient<IClientConfigurationStore, MongoClientConfigurationStore>();

// ...
app.MapDynamicClientRegistration().RequireAuthorization("dcr");
```

Register your store after `AddIdentityServerConfiguration()` so it overrides any default. Keep the endpoint protected with a JWT/scope policy, and store secrets hashed.
