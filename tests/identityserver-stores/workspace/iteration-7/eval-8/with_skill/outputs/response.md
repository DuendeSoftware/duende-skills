# Tenant-aware `IClientStore` (shared database, `TenantId` column)

> If you're on Duende Storage, consider **Spaces** for managed multi-tenancy. Below is the hand-rolled EF Core approach.

## Tenant context

```csharp
public interface ITenantContext
{
    string TenantId { get; }
}
```

(Resolve it per request, e.g. from host/path, and register as scoped.)

## Entities + DbContext

```csharp
using Microsoft.EntityFrameworkCore;

public sealed class TenantClient
{
    public int Id { get; set; }
    public string TenantId { get; set; } = default!;
    public string ClientId { get; set; } = default!;
    public string? ClientName { get; set; }
    public bool Enabled { get; set; } = true;
    public List<string> AllowedGrantTypes { get; set; } = [];
    public List<string> AllowedScopes { get; set; } = [];
    public List<string> RedirectUris { get; set; } = [];
    public List<string> SecretHashes { get; set; } = [];
    public bool RequirePkce { get; set; } = true;

    public Duende.IdentityServer.Models.Client ToIdentityServerClient() => new()
    {
        ClientId = ClientId,
        ClientName = ClientName,
        Enabled = Enabled,
        AllowedGrantTypes = AllowedGrantTypes,
        AllowedScopes = AllowedScopes,
        RedirectUris = RedirectUris,
        ClientSecrets = SecretHashes.Select(h => new Duende.IdentityServer.Models.Secret(h)).ToList(),
        RequirePkce = RequirePkce
    };
}

public sealed class AppDbContext(DbContextOptions<AppDbContext> options) : DbContext(options)
{
    public DbSet<TenantClient> Clients => Set<TenantClient>();

    protected override void OnModelCreating(ModelBuilder b)
    {
        b.Entity<TenantClient>(e =>
        {
            e.Property(x => x.TenantId).IsRequired().HasMaxLength(100);
            e.Property(x => x.ClientId).IsRequired().HasMaxLength(200);
            // ClientId unique per tenant, and an index for the lookup
            e.HasIndex(x => new { x.TenantId, x.ClientId }).IsUnique();
            e.PrimitiveCollection(x => x.AllowedGrantTypes);
            e.PrimitiveCollection(x => x.AllowedScopes);
            e.PrimitiveCollection(x => x.RedirectUris);
            e.PrimitiveCollection(x => x.SecretHashes);
        });
    }
}
```

## Store

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Stores;
using Microsoft.EntityFrameworkCore;
using System.Runtime.CompilerServices;

public sealed class TenantAwareClientStore : IClientStore
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;

    public TenantAwareClientStore(AppDbContext db, ITenantContext tenantContext)
    {
        _db = db;
        _tenantContext = tenantContext;
    }

    public async Task<Client?> FindClientByIdAsync(string clientId, CancellationToken ct = default)
    {
        var tenantId = _tenantContext.TenantId;
        var entity = await _db.Clients
            .AsNoTracking()
            .Where(c => c.TenantId == tenantId && c.ClientId == clientId)
            .FirstOrDefaultAsync(ct);

        return entity?.ToIdentityServerClient();
    }

    // v8+: GetAllClientsAsync (omit on v7, and drop the CancellationToken parameters)
    public async IAsyncEnumerable<Client> GetAllClientsAsync(
        [EnumeratorCancellation] CancellationToken ct = default)
    {
        var tenantId = _tenantContext.TenantId;
        await foreach (var entity in _db.Clients.AsNoTracking()
                           .Where(c => c.TenantId == tenantId)
                           .AsAsyncEnumerable()
                           .WithCancellation(ct))
        {
            yield return entity.ToIdentityServerClient();
        }
    }
}
```

## Registration

```csharp
builder.Services.AddDbContext<AppDbContext>(o =>
    o.UseSqlServer(builder.Configuration.GetConnectionString("IdentityServer")));
builder.Services.AddScoped<ITenantContext, HttpTenantContext>();

builder.Services.AddIdentityServer()
    .AddClientStore<TenantAwareClientStore>();
```

Important:
- **Caching:** don't blindly add `AddClientStoreCache<TenantAwareClientStore>()` — the default cache key is just the `clientId`, so tenant A's cached client could be served to tenant B if client IDs collide. Either make client IDs globally unique, or write your own caching decorator keyed by `tenantId + clientId`.
- **Operational data** must also be tenant-isolated (persisted grants, sessions, signing keys); a shared `PersistedGrantDbContext` without tenant filtering lets a token for one tenant be looked up in another. Also consider per-tenant issuer.
- Always filter by `TenantId` in the query itself (never only after loading), and fail closed if `TenantId` is missing.
