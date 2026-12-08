# Blazor Server: expiring tokens and the missing `HttpContext`

## What's going on
A Blazor Server circuit is a long-lived **SignalR connection**. `HttpContext` exists only for the first HTTP request that sets up the circuit. After that, `IHttpContextAccessor.HttpContext` is `null`, or holds stale data.

The default `IUserTokenStore` keeps tokens in the **authentication cookie**, which it reads and writes through `HttpContext`. Inside the circuit:
- it can't read the current tokens reliably, and
- it can't **write a refreshed token back** to the cookie, because there's no HTTP response to set it on.

So when the access token expires, the refresh either fails or isn't persisted, and API calls start returning 401. Calling `HttpContext.GetUserAccessTokenAsync()` in a component fails for the same reason.

## Fix
1. Use `AddBlazorServerAccessTokenManagement<TStore>()` with a **server-side, persistent `IUserTokenStore`**, for example a database.
2. Capture the tokens in `OnTokenValidated`, while `HttpContext` is still available.
3. Call APIs through `IHttpClientFactory` clients that have the user token handler. The library refreshes and stores tokens in your store.

### Program.cs

```csharp
using Duende.AccessTokenManagement.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddRazorComponents().AddInteractiveServerComponents();
builder.Services.AddDbContextFactory<AppDbContext>(o => o.UseSqlServer(builder.Configuration.GetConnectionString("Db")));

builder.Services.AddAuthentication(o =>
    {
        o.DefaultScheme = "cookie";
        o.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie", o =>
    {
        o.Events.OnSigningOut = async e => await e.HttpContext.RevokeRefreshTokenAsync();
    })
    .AddOpenIdConnect("oidc", options =>
    {
        options.Authority = "https://sts.example.com";
        options.ClientId = "blazor";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("invoice");
        options.Scope.Add("offline_access"); // needed for refresh
        options.MapInboundClaims = false;
        options.SaveTokens = true;

        options.Events.OnTokenValidated = async context =>
        {
            var store = context.HttpContext.RequestServices.GetRequiredService<IUserTokenStore>();
            var token = new UserToken
            {
                AccessToken = context.TokenEndpointResponse?.AccessToken,
                RefreshToken = context.TokenEndpointResponse?.RefreshToken,
                Expiration = DateTimeOffset.UtcNow.AddSeconds(
                    int.Parse(context.TokenEndpointResponse?.ExpiresIn ?? "3600"))
            };
            await store.StoreTokenAsync(context.Principal!, token);
        };
    });

builder.Services.AddOpenIdConnectAccessTokenManagement()
    .AddBlazorServerAccessTokenManagement<ServerSideTokenStore>();

builder.Services.AddUserAccessTokenHttpClient("invoices",
    configureClient: c => c.BaseAddress = new Uri("https://api.example.com/invoices/"));

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.UseAntiforgery();
app.MapRazorComponents<App>().AddInteractiveServerRenderMode();
app.Run();
```

### Persistent token store

```csharp
public class ServerSideTokenStore(IDbContextFactory<AppDbContext> dbFactory) : IUserTokenStore
{
    public async Task<UserToken> GetTokenAsync(ClaimsPrincipal user, UserTokenRequestParameters? parameters = null)
    {
        var sub = user.FindFirst("sub")?.Value;
        await using var db = await dbFactory.CreateDbContextAsync();
        var stored = await db.UserTokens.FindAsync(sub);
        return new UserToken
        {
            AccessToken = stored?.AccessToken,
            RefreshToken = stored?.RefreshToken,
            Expiration = stored?.Expiration ?? DateTimeOffset.MinValue
        };
    }

    public async Task StoreTokenAsync(ClaimsPrincipal user, UserToken token, UserTokenRequestParameters? parameters = null)
    {
        var sub = user.FindFirst("sub")?.Value;
        await using var db = await dbFactory.CreateDbContextAsync();
        var stored = await db.UserTokens.FindAsync(sub);
        if (stored is null)
        {
            stored = new StoredUserToken { SubjectId = sub! };
            db.UserTokens.Add(stored);
        }
        stored.AccessToken = token.AccessToken;
        stored.RefreshToken = token.RefreshToken;
        stored.Expiration = token.Expiration;
        await db.SaveChangesAsync();
    }

    public async Task ClearTokenAsync(ClaimsPrincipal user, UserTokenRequestParameters? parameters = null)
    {
        var sub = user.FindFirst("sub")?.Value;
        await using var db = await dbFactory.CreateDbContextAsync();
        var stored = await db.UserTokens.FindAsync(sub);
        if (stored is not null)
        {
            db.UserTokens.Remove(stored);
            await db.SaveChangesAsync();
        }
    }
}
```

### In components

```razor
@inject IHttpClientFactory Factory
@code {
    private string? data;
    protected override async Task OnInitializedAsync()
    {
        // ❌ Don't use HttpContext.GetUserAccessTokenAsync() here
        var client = Factory.CreateClient("invoices");
        data = await client.GetStringAsync("");
    }
}
```

The handler resolves the user from the circuit's `AuthenticationStateProvider`, reads tokens from your store, refreshes them when they expire and saves the new ones.

## Checklist
- `offline_access` is requested, and `SaveTokens = true`.
- The token store is persistent and server-side. Encrypt refresh tokens at rest.
- Refresh tokens are revoked on sign-out, and the store entry is cleared.
- No `HttpContext` is used inside components.
