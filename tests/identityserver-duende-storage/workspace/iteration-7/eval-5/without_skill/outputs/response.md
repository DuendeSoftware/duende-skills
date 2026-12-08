# Separate configuration and operational databases

I'm using the EF Core stores here, because they directly support separate connection strings per store.

```json
"ConnectionStrings": {
  "Configuration": "Server=...;Database=IdsConfig;...",
  "Operational": "Server=...;Database=IdsOperational;..."
}
```
```csharp
var cfgCs = builder.Configuration.GetConnectionString("Configuration");
var opCs  = builder.Configuration.GetConnectionString("Operational");
var asm = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(o => o.ConfigureDbContext = b =>
        b.UseSqlServer(cfgCs, s => s.MigrationsAssembly(asm)))
    .AddOperationalStore(o =>
    {
        o.ConfigureDbContext = b => b.UseSqlServer(opCs, s => s.MigrationsAssembly(asm));
        o.EnableTokenCleanup = true;
    })
    .AddServerSideSessions();
```
Signing keys (automatic key management) are stored in the operational store's `Keys` table.

## Migrations
```bash
dotnet ef migrations add InitConfig -c ConfigurationDbContext -o Migrations/Config
dotnet ef migrations add InitOperational -c PersistedGrantDbContext -o Migrations/Operational
# CI: generate idempotent scripts per database
dotnet ef migrations script -i -c ConfigurationDbContext -o config.sql
dotnet ef migrations script -i -c PersistedGrantDbContext -o operational.sql
```
Apply each script to its own database, or call `Database.Migrate()` on each context at startup in dev. If Duende Storage has a similar API, register two named storage instances, one per connection string, and run its migrator against each.
