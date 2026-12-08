# Multi-Issuer vs. per-tenant isolation

"Multi-issuer" (letting one IdentityServer answer to several host names, so the issuer comes from the request host) only changes the **issuer value**. Clients, grants, keys and stores stay shared. That's fine for vanity domains, but it does **not** isolate customers.

For real per-customer isolation (separate clients, persisted grants and issuer) inside one deployment, use a **tenant-partitioned setup**. If your Duende version offers Spaces (tenant partitioning), use that. Otherwise build it yourself:

1. **Resolve the tenant per request** from the host (`acme.login.example.com`) or a path prefix (`/t/acme`).
2. **Issuer per tenant**: don't set a global `options.IssuerUri`. Let it come from the request, or set it in middleware with `context.SetIdentityServerOrigin(...)` / `SetIdentityServerBasePath(...)`.
3. **Tenant-scoped stores**: write your own `IClientStore`, `IResourceStore`, `IPersistedGrantStore` (or EF stores with a TenantId query filter) so every lookup is filtered by the current tenant.
4. Use separate cookie names/paths per tenant, and optionally separate signing keys.

```csharp
builder.Services.AddScoped<ITenantContext, TenantContext>();
builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddClientStore<TenantClientStore>()
    .AddResourceStore<TenantResourceStore>()
    .AddPersistedGrantStore<TenantGrantStore>();

app.Use(async (ctx, next) =>
{
    var tenant = ResolveTenant(ctx); // host or /t/{name}
    if (tenant is null) { ctx.Response.StatusCode = 404; return; }
    ctx.RequestServices.GetRequiredService<ITenantContext>().Tenant = tenant;
    ctx.Request.PathBase = $"/t/{tenant.Name}";
    await next();
});
app.UseIdentityServer();
```

**Recommendation:** Multi-Issuer alone is not enough. Use tenant partitioning (Spaces). If you need hard isolation (compliance, different keys or DBs), run a separate deployment per customer.
