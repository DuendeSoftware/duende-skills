# Hosting pattern and IssuerUri

## Host IdentityServer separately (recommended)
Co-hosting with your API is technically possible but not recommended:

| Pattern | Pros | Cons |
|---|---|---|
| **Separate host (recommended)** | Minimal attack surface, independent scaling/deploys, clear security boundary | One more deployment artifact |
| Shared with API | Fewer projects | Larger attack surface, conflicting middleware/auth (cookies + JWT bearer), coupled releases, an API bug can compromise your token issuer |

IdentityServer issues the credentials for your whole system; keep it small and isolated. The deployment-complexity cost is modest (one more container/app service; Aspire or a CI template helps).

Start:
```bash
dotnet new install Duende.Templates
dotnet new duende-is-empty -n IdentityServer   # or duende-is-inmem / duende-is-aspid
```

```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
    {
        options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
        // IssuerUri intentionally NOT set
    })
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();
app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/", () => "Hello World!");
app.Run();
```
Your API then becomes a separate project using `AddAuthentication().AddJwtBearer(o => o.Authority = "https://identity.example.com")`.

## IssuerUri: let it be inferred
- Default: inferred from the request URL (lowercased). Recommended.
- Set it explicitly **only** when IdentityServer is reached at a different address than the issuer clients expect (e.g. internal Kubernetes service name vs public hostname).
- If you set it, every client/API must use that exact value or token validation fails (issuer mismatch).
- Behind a proxy, fix wrong scheme/host with forwarded headers (`UseForwardedHeaders()` / `ASPNETCORE_FORWARDEDHEADERS_ENABLED=true`), not with `IssuerUri`.
