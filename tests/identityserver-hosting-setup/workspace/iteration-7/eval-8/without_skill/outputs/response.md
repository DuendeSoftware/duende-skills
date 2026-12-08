# Complete IdentityServer with interactive client

`Config.cs`:
```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

public static class Config
{
    public static IEnumerable<IdentityResource> IdentityResources => new IdentityResource[]
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    };

    public static IEnumerable<ApiScope> ApiScopes => new[]
    {
        new ApiScope("weatherapi", "Weather API")
    };

    public static IEnumerable<Client> Clients => new[]
    {
        new Client
        {
            ClientId = "webapp",
            ClientName = "Web App",
            ClientSecrets = { new Secret("webapp-secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            RedirectUris = { "https://webapp.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://webapp.example.com/signout-callback-oidc" },
            AllowOfflineAccess = true,
            AllowedScopes =
            {
                IdentityServerConstants.StandardScopes.OpenId,
                IdentityServerConstants.StandardScopes.Profile,
                "weatherapi"
            }
        }
    };
}
```

`Program.cs`:
```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddRazorPages();   // login/consent/logout UI

builder.Services.AddIdentityServer(options =>
    {
        options.Events.RaiseErrorEvents = true;
        options.Events.RaiseFailureEvents = true;
        options.Events.RaiseSuccessEvents = true;
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddTestUsers(TestUsers.Users);   // dev only; use ASP.NET Identity in prod

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages().RequireAuthorization();

app.Run();
```

Interactive flows need a login UI — get it via `dotnet new install Duende.Templates` then `dotnet new duende-is-ui` (or start from `duende-is-inmem`). Store the client secret securely in production.

Web app side:
```csharp
.AddOpenIdConnect("oidc", o =>
{
    o.Authority = "https://identity.example.com";
    o.ClientId = "webapp";
    o.ClientSecret = "webapp-secret";
    o.ResponseType = "code";
    o.Scope.Add("profile"); o.Scope.Add("weatherapi"); o.Scope.Add("offline_access");
    o.SaveTokens = true;
    o.GetClaimsFromUserInfoEndpoint = true;
});
```
