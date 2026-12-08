# IdentityServer with identity resources, API scope and interactive client

```bash
dotnet new install Duende.Templates
dotnet new duende-is-ui   # adds login/logout/consent Razor Pages UI to the project
```

`Config.cs`:
```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

public static class Config
{
    public static IEnumerable<IdentityResource> IdentityResources =>
    [
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    ];

    public static IEnumerable<ApiScope> ApiScopes =>
    [
        new ApiScope("weatherapi", "Weather API")
    ];

    public static IEnumerable<Client> Clients =>
    [
        new Client
        {
            ClientId = "webapp",
            ClientName = "Web App",
            ClientSecrets = { new Secret("change-me".Sha256()) },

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
    ];
}
```

`Program.cs`:
```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddRazorPages();

builder.Services.AddIdentityServer(options =>
    {
        options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
        options.Events.RaiseErrorEvents = true;
        options.Events.RaiseFailureEvents = true;
        options.Events.RaiseSuccessEvents = true;
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddTestUsers(TestUsers.Users);   // dev only; use AddAspNetIdentity<T>() in production

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();   // includes UseAuthentication
app.UseAuthorization();    // required by the UI

app.MapRazorPages().RequireAuthorization();
app.Run();
```

(`TestUsers` comes from the quickstart UI; alternatively `dotnet new duende-is-inmem` scaffolds all of this.)

Client side (webapp):
```csharp
builder.Services.AddAuthentication(o => { o.DefaultScheme = "Cookies"; o.DefaultChallengeScheme = "oidc"; })
    .AddCookie("Cookies")
    .AddOpenIdConnect("oidc", o =>
    {
        o.Authority = "https://identity.example.com";
        o.ClientId = "webapp";
        o.ClientSecret = "change-me";
        o.ResponseType = "code";
        o.Scope.Add("profile"); o.Scope.Add("weatherapi"); o.Scope.Add("offline_access");
        o.SaveTokens = true;
        o.GetClaimsFromUserInfoEndpoint = true;
    });
```

Production: real secret from a secret store, persistent stores (EF/Duende Storage), shared data protection, and exclude the `keys/` folder from git.
