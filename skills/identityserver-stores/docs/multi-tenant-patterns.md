## Multi-Tenant Patterns

> For a managed multi-tenant model prefer **Spaces** (`identityserver-spaces`, requires Duende Storage). The patterns below are for hand-rolled tenancy on EF Core/custom stores. Multi-Issuer alone only varies `iss`; it does not separate data.

Multi-tenant IdentityServer deployments require careful consideration of store boundaries.

### Shared Database (Recommended for Most Cases)

A single `ConfigurationDbContext` and `PersistedGrantDbContext` shared across all tenants. Tenant isolation is enforced at the application layer by scoping queries to a `TenantId` column.

```csharp
// ✅ Shared database with tenant-scoped custom stores
public sealed class TenantAwareClientStore : IClientStore
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;

    public TenantAwareClientStore(AppDbContext db, ITenantContext tenantContext)
    {
        _db = db;
        _tenantContext = tenantContext;
    }

    public async Task<Client?> FindClientByIdAsync(string clientId)
    {
        var entity = await _db.Clients
            .Where(c => c.TenantId == _tenantContext.TenantId && c.ClientId == clientId)
            .FirstOrDefaultAsync();
        return entity?.ToIdentityServerClient();
    }
}
```

### Database-per-Tenant

Each tenant gets its own connection string and EF `DbContext` instance. This provides the strongest data isolation, is appropriate for compliance requirements (GDPR data residency, SOC2 segmentation), and simplifies tenant offboarding.

```csharp
// ✅ Database-per-tenant using a factory pattern for the DbContext
builder.Services.AddIdentityServer()
    .AddClientStore<TenantRoutingClientStore>();

public sealed class TenantRoutingClientStore : IClientStore
{
    private readonly IDbContextFactory<ConfigurationDbContext> _factory;
    private readonly ITenantConnectionStringProvider _connectionStrings;
    private readonly ITenantContext _tenantContext;

    public TenantRoutingClientStore(
        IDbContextFactory<ConfigurationDbContext> factory,
        ITenantConnectionStringProvider connectionStrings,
        ITenantContext tenantContext)
    {
        _factory = factory;
        _connectionStrings = connectionStrings;
        _tenantContext = tenantContext;
    }

    public async Task<Client?> FindClientByIdAsync(string clientId)
    {
        var connStr = await _connectionStrings.GetAsync(_tenantContext.TenantId);
        var options = new DbContextOptionsBuilder<ConfigurationDbContext>()
            .UseSqlServer(connStr)
            .Options;

        await using var ctx = new ConfigurationDbContext(options, new ConfigurationStoreOptions());
        var entity = await ctx.Clients
            .Include(c => c.AllowedScopes)
            .Include(c => c.RedirectUris)
            .FirstOrDefaultAsync(c => c.ClientId == clientId);

        return entity?.ToModel();
    }
}
```

```csharp
// ❌ Avoid: sharing PersistedGrantDbContext across tenants without tenant isolation
// A token issued for tenant A can be looked up by tenant B's store — a security boundary violation
builder.Services.AddOperationalStore(options =>
{
    options.ConfigureDbContext = b => b.UseSqlServer(sharedConnectionString);
    // No tenant filtering applied — all tenants share the same grant store
});
```
