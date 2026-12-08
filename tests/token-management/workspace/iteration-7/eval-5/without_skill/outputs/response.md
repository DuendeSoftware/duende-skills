# User token + client credentials clients

```csharp
using Duende.AccessTokenManagement;
using Duende.AccessTokenManagement.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(o =>
    {
        o.DefaultScheme = "cookie";
        o.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie")
    .AddOpenIdConnect("oidc", o =>
    {
        o.Authority = builder.Configuration["IdentityServer:Authority"];
        o.ClientId = builder.Configuration["IdentityServer:ClientId"];
        o.ClientSecret = builder.Configuration["IdentityServer:ClientSecret"];
        o.ResponseType = "code";
        o.Scope.Add("invoice");
        o.Scope.Add("offline_access");
        o.SaveTokens = true;
    });
builder.Services.AddAuthorization();

// user tokens (also registers client credentials infrastructure)
builder.Services.AddOpenIdConnectAccessTokenManagement();

// machine-to-machine client
builder.Services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("masterdata.client"), c =>
    {
        c.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        c.ClientId = ClientId.Parse("webapp");
        c.ClientSecret = ClientSecret.Parse("secret");
        c.Scope = Scope.Parse("masterdata");
    });

builder.Services.AddHttpClient("invoices", c =>
        c.BaseAddress = new Uri("https://api.example.com/invoices/"))
    .AddUserAccessTokenHandler();

builder.Services.AddHttpClient("masterdata", c =>
        c.BaseAddress = new Uri("https://api.example.com/masterdata/"))
    .AddClientCredentialsTokenHandler(ClientCredentialsClientName.Parse("masterdata.client"));

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World");

app.MapGet("/call-api", async (IHttpClientFactory f, CancellationToken ct) =>
{
    var invoices = await f.CreateClient("invoices").GetStringAsync("", ct);
    var master = await f.CreateClient("masterdata").GetStringAsync("", ct);
    return Results.Ok(new { invoices, master });
}).RequireAuthorization();

app.Run();
```

Alternatively, `AddClientAccessTokenHandler()` uses the OIDC client's own credentials (from the oidc scheme) for client-credentials, without a separate `AddClient` registration.
