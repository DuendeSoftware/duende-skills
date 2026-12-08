# Tenant-aware IClientStore (shared database)

## Tenant context

```csharp
public interface ITenantContext
{
    string TenantId { get; }
}
```

(Implement it from the host, a path segment, or a header. Register it as scoped.)

## EF model and DbContext

```csharp
using Microsoft.EntityFrameworkCore;

public class TenantClient
{
    public int Id { get; set; }
    public string TenantId { get; set; } = default!;
    public string ClientId { get; set; } = default!;
    public string? ClientName { get; set; }
    public bool Enabled { get; set; } = true;
    public string AllowedGrantTypes { get; set; } = "";   // space-separated
    public string AllowedScopes { get; set; } = "";
    public string RedirectUris { get; set; } = "";
    public string SecretHashes { get; set; } = "";        // space-separated Sha256 hashes
    public bool RequirePkce { get; set; } = true;
}

public class AppDbContext(DbContextOptions<AppDbContext> options) : DbContext(options)
{
    public DbSet<TenantClient> Clients => Set<TenantClient>();

    protected override void OnModelCreating(ModelBuilder b)
    {
        b.Entity<TenantClient>(e =>
        {
            e.HasIndex(c => new { c.TenantId, c.ClientId }).IsUnique();
            e.Property(c => c.TenantId).HasMaxLength(64).IsRequired();
            e.Property(c => c.ClientId).HasMaxLength(200).IsRequired();
        });
    }
}
```

## Store

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Stores;
using Microsoft.EntityFrameworkCore;

public class TenantClientStore(AppDbContext db, ITenantContext tenant) : IClientStore
{
    public async Task<Client?> FindClientByIdAsync(string clientId, CancellationToken ct = default)
    {
        var tenantId = tenant.TenantId;
        if (string.IsNullOrEmpty(tenantId)) return null; // fail closed

        var e = await db.Clients.AsNoTracking()
            .SingleOrDefaultAsync(c => c.TenantId == tenantId && c.ClientId == clientId, ct);

        if (e is null) return null;

        static ICollection<string> Split(string s) =>
            s.Split(' ', StringSplitOptions.RemoveEmptyEntries).ToList();

        return new Client
        {
            ClientId = e.ClientId,
            ClientName = e.ClientName,
            Enabled = e.Enabled,
            AllowedGrantTypes = Split(e.AllowedGrantTypes),
            AllowedScopes = Split(e.AllowedScopes),
            RedirectUris = Split(e.RedirectUris),
            ClientSecrets = Split(e.SecretHashes).Select(h => new Secret(h)).ToList(),
            RequirePkce = e.RequirePkce
        };
    }
}
```

(In v7, the interface method has no `CancellationToken`. Match the signature to your version.)

## Registration

```csharp
var cs = builder.Configuration.GetConnectionString("IdentityServer");

builder.Services.AddDbContext<AppDbContext>(o => o.UseSqlServer(cs));
builder.Services.AddScoped<ITenantContext, HttpTenantContext>();
builder.Services.AddHttpContextAccessor();

builder.Services.AddIdentityServer()
    .AddClientStore<TenantClientStore>()
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryIdentityResources(Config.IdentityResources);
```

Important points:
- **Don't use `AddClientStoreCache` as is.** The default cache key is just `clientId`, so tenant A's client could be served to tenant B. Either skip caching or write a caching decorator whose key includes the tenant, for example `$"{tenantId}:{clientId}"`.
- Always filter on `TenantId` (or use an EF global query filter on `AppDbContext`) and fail closed when there's no tenant.
- Other per-tenant concerns: issuer URI, signing keys, CORS (`ICorsPolicyService`), and the operational store all need tenant isolation too.
