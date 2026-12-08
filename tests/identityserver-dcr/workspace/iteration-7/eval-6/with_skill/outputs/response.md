# Custom MongoDB `IClientConfigurationStore`

## The interface

Per the Duende docs, `IClientConfigurationStore` (namespace `Duende.IdentityServer.Configuration.RequestProcessing`) has a **single member**:

```csharp
public interface IClientConfigurationStore
{
    /// Adds a client to the configuration store.
    Task AddAsync(Client client);
}
```

There are no Find/Update/Delete methods. Reading clients back is IdentityServer's job via `IClientStore`, so you implement that against the same MongoDB collection too.

## Skeleton

```csharp
using Duende.IdentityServer.Configuration.RequestProcessing;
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
        // Secrets arrive already hashed by the DCR pipeline; never store the plaintext.
        await _clients.InsertOneAsync(client);
        _logger.LogInformation("Registered dynamic client {ClientId}", client.ClientId);
    }
}

// So IdentityServer can find the registered clients
public class MongoClientStore : IClientStore
{
    private readonly IMongoCollection<Client> _clients;
    public MongoClientStore(IMongoDatabase db) => _clients = db.GetCollection<Client>("clients");

    public async Task<Client?> FindClientByIdAsync(string clientId) =>
        await _clients.Find(c => c.ClientId == clientId).FirstOrDefaultAsync();
}
```

In practice, map `Client` to your own document type (with an `_id`, unique index on `ClientId`) rather than serializing `Client` directly.

## Registration

```csharp
builder.Services.AddSingleton<IMongoClient>(_ => new MongoClient(builder.Configuration.GetConnectionString("Mongo")));
builder.Services.AddSingleton(sp => sp.GetRequiredService<IMongoClient>().GetDatabase("identity"));

builder.Services.AddIdentityServer()
    .AddClientStore<MongoClientStore>()
    /* resources... */;

builder.Services.AddIdentityServerConfiguration();
builder.Services.AddTransient<IClientConfigurationStore, MongoClientConfigurationStore>();

app.MapDynamicClientRegistration().RequireAuthorization("dcr");
```

Remove `AddInMemoryClients` (or combine) so IdentityServer reads from the same store the DCR endpoint writes to.
