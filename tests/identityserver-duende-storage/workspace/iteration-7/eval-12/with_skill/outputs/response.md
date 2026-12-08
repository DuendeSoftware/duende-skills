# SQLite in-memory tests with Duende Storage

`Data Source=:memory:` is **not supported**. Duende Storage opens and closes connections per operation, and every new `:memory:` connection is a brand-new empty database. The schema created by `MigrateAsync` disappears, so the next operation fails with `Table __schema_info is missing`.

Use the purpose-built **`AddSqliteInMemory()`** (or `AddSqliteInMemory("name")` for a named shared database). It keeps one in-memory database alive for the lifetime of the `ServiceProvider`. Then give **each test its own `ServiceProvider`** and run `MigrateAsync` before using the stores.

```bash
dotnet add package Duende.Storage.Sqlite
```

```csharp
using Duende.IdentityServer.Admin;
using Duende.IdentityServer.Admin.Clients;
using Duende.IdentityServer.Stores;
using Duende.Storage.Schema;
using Duende.Storage.Sqlite;
using Microsoft.Extensions.DependencyInjection;

public sealed class StorageFixture : IAsyncLifetime
{
    public ServiceProvider Services { get; private set; } = default!;

    public async Task InitializeAsync()
    {
        var services = new ServiceCollection();
        services.AddLogging();
        services.AddIdentityServer()
            .AddStorage(storage => storage.AddSqliteInMemory())   // NOT Data Source=:memory:
            .AddConfigurationStorage()
            .AddOperationalStorage();

        // disable the background purge in tests if you assert on expired data
        services.Configure<StoragePurgeOptions>(o => o.EnablePurge = false);

        Services = services.BuildServiceProvider();
        await Services.GetRequiredService<IStorageInstanceSchema>().MigrateAsync(CancellationToken.None);
    }

    public async Task DisposeAsync() => await Services.DisposeAsync();  // database goes away with the provider
}

public class ClientAdminTests : IAsyncLifetime
{
    private readonly StorageFixture _fx = new();   // new provider (and DB) per test → isolation
    public Task InitializeAsync() => _fx.InitializeAsync();
    public Task DisposeAsync() => _fx.DisposeAsync();

    [Fact]
    public async Task Created_client_is_found_by_runtime_store()
    {
        using var scope = _fx.Services.CreateScope();
        var admin = scope.ServiceProvider.GetRequiredService<IClientAdmin>();

        var result = await admin.CreateAsync(new CreateClient
        {
            ClientId = "test",
            AllowedGrantTypes = ["client_credentials"],
            ClientSecrets = [ new CreateClientSecret { PlaintextValue = "s3cret" } ]
        }, CancellationToken.None);
        Assert.True(result.IsSuccess, string.Join("; ", result.Errors));

        var store = scope.ServiceProvider.GetRequiredService<IClientStore>();
        Assert.NotNull(await store.FindClientByIdAsync("test"));
    }
}
```

## With `WebApplicationFactory`

```csharp
builder.ConfigureTestServices(services =>
{
    services.AddIdentityServerBuilder()          // or re-register as in Program.cs
        .AddStorage(s => s.AddSqliteInMemory());
});
// then: await factory.Services.GetRequiredService<IStorageInstanceSchema>().MigrateAsync(ct);
```

A simpler pattern is to have `Program.cs` choose the provider from configuration (e.g. `Storage:Provider=SqliteInMemory` in the test environment), so you don't register a second provider for the same instance. That would throw `InvalidOperationException`.

## Tips
- Using named storage instances? Call `AddSqliteInMemory("name")` per instance and migrate each one through `IStorageInstanceSchemaFactory.GetStorageInstanceSchema(id, ct)`. `IStorageInstanceSchema` only covers the default instance.
- For tests that need a real file, `AddSqlite(o => o.ConnectionString = $"Data Source={Path.GetTempFileName()}")` also works. Delete the file afterwards.
- SQLite is for tests and local dev only. Run a few integration tests against your production database (SQL Server, PostgreSQL or Oracle) too, e.g. with Testcontainers.
