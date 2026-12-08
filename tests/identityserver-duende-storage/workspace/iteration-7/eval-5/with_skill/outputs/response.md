# Separate configuration and operational databases with Duende Storage

Each data category (`configuration`, `operational`, …) maps to a **storage instance**. Anything you don't map falls back to the default instance. Below, configuration uses the default instance and operational data uses a named `operational` instance.

```csharp
using Duende.IdentityServer;
using Duende.Storage;
using Duende.Storage.MsSql;   // or PostgreSql / Oracle; SQLite only for dev/tests
using Duende.Storage.Schema;
using Microsoft.Data.SqlClient;

var builder = WebApplication.CreateBuilder(args);

var configConn = builder.Configuration.GetConnectionString("IdentityServerConfiguration")
    ?? throw new InvalidOperationException("Configuration connection string missing.");
var opsConn = builder.Configuration.GetConnectionString("IdentityServerOperational")
    ?? throw new InvalidOperationException("Operational connection string missing.");

var operationalInstanceId = StorageInstanceId.Create("operational");

// Provider-native connection factories (SQL Server: CreateSqlConnection delegate)
builder.Services.AddSingleton<CreateSqlConnection>(_ => () => new SqlConnection(configConn));
builder.Services.AddKeyedSingleton<CreateSqlConnection>("operational", (_, _) => () => new SqlConnection(opsConn));

builder.Services.AddIdentityServer()
    // default instance → configuration DB
    .AddStorage(storage => storage.AddMsSql(_ => { }))
    .AddConfigurationStorage()
    // named instance → operational DB (named instances need the resolver overload)
    .AddStorage(operationalInstanceId, storage =>
        storage.AddMsSql(sp => sp.GetRequiredKeyedService<CreateSqlConnection>("operational")))
    .AddOperationalStorage(operationalInstanceId)   // grants, sessions, signing keys, device codes, PAR
    .AddServerSideSessions();

var app = builder.Build();
```

Rules:
- Each category maps to exactly **one** instance. Mapping it twice, or picking a second provider for the same instance, throws `InvalidOperationException`.
- Purge and outbox processing are registered once and find every instance on their own.
- If you add User Management later, `AddUserManagement()` without its own instance uses the default (configuration) DB. For a dedicated DB, use `AddStorage(umId, …)` + `AddUserManagement(umId, …)`.

## Migrating both databases

`IStorageInstanceSchema.MigrateAsync` only migrates the **default** instance. Migrate every instance through the factory.

**Local dev / single process only:**

```csharp
if (app.Environment.IsDevelopment())
{
    var ct = CancellationToken.None;
    var factory = app.Services.GetRequiredService<IStorageInstanceSchemaFactory>();
    await (await factory.GetStorageInstanceSchema(StorageInstanceId.Default, ct)).MigrateAsync(ct);
    await (await factory.GetStorageInstanceSchema(operationalInstanceId, ct)).MigrateAsync(ct);
}
```

**Shared environments (production, scale-out):** don't migrate at startup. Concurrent migrations are unsafe, and the app shouldn't hold DDL rights. Run the Duende CLI once per database as a pipeline step before the app starts. The CLI migrates one connection string at a time:

```bash
dotnet tool install --global Duende.Cli

DUENDE_STORAGE_CONNECTION_STRING="$CONFIG_DB_DDL" duende storage migrate --provider mssql
DUENDE_STORAGE_CONNECTION_STRING="$OPS_DB_DDL"    duende storage migrate --provider mssql

# gate: exit 0 ok, 1 invalid/failed, 2 migration pending
DUENDE_STORAGE_CONNECTION_STRING="$CONFIG_DB" duende storage verify --provider mssql
DUENDE_STORAGE_CONNECTION_STRING="$OPS_DB"    duende storage verify --provider mssql
```

You can also have the app fail readiness until `CheckVersionAsync()` reports `IsCompatible` for **both** instances.
