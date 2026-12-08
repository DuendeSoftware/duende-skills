# Custom MongoDB `IClientConfigurationStore`

## The interface

In `Duende.IdentityServer.Configuration`:

```csharp
namespace Duende.IdentityServer.Configuration.RequestProcessing; // namespace may vary by version

public interface IClientConfigurationStore
{
    /// Adds a client to the configuration store.
    Task AddAsync(Client client);
}
```

DCR only *writes* through this store. IdentityServer *reads* clients via `IClientStore`, so with MongoDB you need both: your DCR store writes, and a Mongo `IClientStore` reads from the same collection.

## Skeleton implementation

```csharp
using Duende.IdentityServer.Configuration.RequestProcessing;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Stores;
using MongoDB.Driver;

public class MongoClientDocument
{
    public string Id { get; set; } = default!; // = ClientId
    public Client Client { get; set; } = default!; // or map to your own DTO
    public DateTime CreatedUtc { get; set; }
}

public class MongoClientConfigurationStore : IClientConfigurationStore
{
    private readonly IMongoCollection<MongoClientDocument> _clients;
    private readonly ILogger<MongoClientConfigurationStore> _logger;

    public MongoClientConfigurationStore(IMongoDatabase db, ILogger<MongoClientConfigurationStore> logger)
    {
        _clients = db.GetCollection<MongoClientDocument>("clients");
        _logger = logger;
    }

    public async Task AddAsync(Client client)
    {
        // Client secrets arrive already hashed (DCR hashes before persisting) — never store plaintext.
        var doc = new MongoClientDocument
        {
            Id = client.ClientId,
            Client = client,
            CreatedUtc = DateTime.UtcNow
        };
        await _clients.InsertOneAsync(doc);
        _logger.LogInformation("Registered dynamic client {ClientId}", client.ClientId);
    }
}

public class MongoClientStore : IClientStore
{
    private readonly IMongoCollection<MongoClientDocument> _clients;
    public MongoClientStore(IMongoDatabase db) => _clients = db.GetCollection<MongoClientDocument>("clients");

    public async Task<Client?> FindClientByIdAsync(string clientId)
    {
        var doc = await _clients.Find(c => c.Id == clientId).FirstOrDefaultAsync();
        return doc?.Client;
    }
}
```

(Serializing the `Client` model directly works but is brittle — `Secret`, `ClientClaim`, and collections may need class maps. A dedicated DTO with mapping is more robust.)

## Registration

```csharp
builder.Services.AddSingleton<IMongoClient>(_ => new MongoClient(builder.Configuration.GetConnectionString("Mongo")));
builder.Services.AddSingleton(sp => sp.GetRequiredService<IMongoClient>().GetDatabase("identity"));

builder.Services.AddIdentityServer()
    /* resources, scopes */
    .AddClientStore<MongoClientStore>();   // read side

builder.Services.AddIdentityServerConfiguration();
builder.Services.AddTransient<IClientConfigurationStore, MongoClientConfigurationStore>(); // write side

// ...
app.MapDynamicClientRegistration().RequireAuthorization("dcr");
```

Create a unique index on `Id` (default `_id` is unique already) and seed your static clients (`web.app`, `dcr.manager`) into the collection, or compose an `IClientStore` that checks in-memory clients first then Mongo.
