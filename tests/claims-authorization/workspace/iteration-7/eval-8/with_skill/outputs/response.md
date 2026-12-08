# Azure AD (Entra ID) external login with claim mapping

There are two stages:

1. **The OIDC handler with `ClaimActions`.** This decides which claims from Azure AD are kept, and under which names, in the temporary external cookie.
2. **The login callback.** This reads the external cookie, finds or provisions the local user, maps `oid` and `groups` to your internal claims, signs in to IdentityServer's session, and deletes the external cookie.

## 1. Handler configuration (Program.cs)

```csharp
using Duende.IdentityModel;
using Duende.IdentityServer;

builder.Services.AddIdentityServer(options => options.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users);

builder.Services.AddAuthentication()
    .AddOpenIdConnect("aad", "Azure AD", options =>
    {
        options.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        options.SignOutScheme = IdentityServerConstants.SignoutScheme;

        options.Authority = $"https://login.microsoftonline.com/{builder.Configuration["AzureAd:TenantId"]}/v2.0";
        options.ClientId = builder.Configuration["AzureAd:ClientId"];
        options.ClientSecret = builder.Configuration["AzureAd:ClientSecret"];
        options.ResponseType = "code";
        options.CallbackPath = "/signin-aad";
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("email");

        options.MapInboundClaims = false;           // keep "oid", "groups", "sub" short names
        options.GetClaimsFromUserInfoEndpoint = false;
        options.TokenValidationParameters.NameClaimType = JwtClaimTypes.Name;
        options.TokenValidationParameters.RoleClaimType = JwtClaimTypes.Role;

        // Whitelist: remove default claim actions, then map only what you need
        options.ClaimActions.Clear();
        options.ClaimActions.MapJsonKey("oid", "oid");
        options.ClaimActions.MapJsonKey(JwtClaimTypes.Email, "email");
        options.ClaimActions.MapJsonKey(JwtClaimTypes.Name, "name");
        options.ClaimActions.MapJsonKey("groups", "groups");   // array → one claim per group
        options.ClaimActions.MapJsonKey(JwtClaimTypes.Role, "roles"); // AAD app roles, if used
    });

builder.Services.AddRazorPages();
```

Without `ClaimActions.Clear()` and an explicit map, the handler keeps whatever Azure AD sends, and the external cookie can get large. Azure AD only emits `groups` if you enable the groups claim in the app registration (Token configuration). With many groups it sends an overage indicator instead, and you'd need Microsoft Graph to read them.

## 2. Login callback (ExternalLogin/Callback)

```csharp
using System.Security.Claims;
using Duende.IdentityModel;
using Duende.IdentityServer;
using Microsoft.AspNetCore.Authentication;

public class CallbackModel(IUserService userService, ILogger<CallbackModel> logger) : PageModel
{
    // AAD group object IDs → internal roles
    private static readonly Dictionary<string, string> AadGroupRoleMap = new()
    {
        ["3f2a...-finance-group-id"] = "finance",
        ["9c1b...-admins-group-id"]  = "admin",
    };

    public async Task<IActionResult> OnGet()
    {
        var result = await HttpContext.AuthenticateAsync(
            IdentityServerConstants.ExternalCookieAuthenticationScheme);
        if (result?.Succeeded != true)
            throw new InvalidOperationException("External authentication error");

        var externalUser = result.Principal!;
        var provider = result.Properties!.Items["scheme"]!;

        // Use the stable AAD object id as the provider key (not "sub", which is pairwise per app)
        var providerUserId =
            externalUser.FindFirstValue("oid")
            ?? externalUser.FindFirstValue(JwtClaimTypes.Subject)
            ?? throw new InvalidOperationException("Unknown user id");

        var user = await userService.FindByExternalProviderAsync(provider, providerUserId)
                   ?? await userService.ProvisionUserAsync(provider, providerUserId, externalUser.Claims);

        var isuser = new IdentityServerUser(user.SubjectId)
        {
            DisplayName = user.DisplayName,
            IdentityProvider = provider,
            AdditionalClaims = MapAzureAdClaims(externalUser.Claims)
        };

        // Preserve sid / id_token for external sign-out
        var localProps = new AuthenticationProperties();
        var sid = externalUser.FindFirstValue(JwtClaimTypes.SessionId);
        if (sid != null) isuser.AdditionalClaims.Add(new Claim(JwtClaimTypes.SessionId, sid));
        var idToken = result.Properties.GetTokenValue("id_token");
        if (idToken != null) localProps.StoreTokens([new AuthenticationToken { Name = "id_token", Value = idToken }]);

        await HttpContext.SignInAsync(isuser, localProps);
        await HttpContext.SignOutAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);

        var returnUrl = result.Properties.Items["returnUrl"] ?? "~/";
        return Redirect(returnUrl);
    }

    private static ICollection<Claim> MapAzureAdClaims(IEnumerable<Claim> claims)
    {
        var mapped = new List<Claim>();

        var oid = claims.FirstOrDefault(c => c.Type == "oid")?.Value;
        if (oid is not null)
            mapped.Add(new Claim("aad_oid", oid));            // internal correlation claim

        foreach (var group in claims.Where(c => c.Type == "groups"))
            if (AadGroupRoleMap.TryGetValue(group.Value, out var role))
                mapped.Add(new Claim(JwtClaimTypes.Role, role)); // groups → internal roles

        return mapped;
    }
}
```

## 3. Getting the mapped claims into tokens

The claims are now in the session principal. They still only reach tokens through `IProfileService` and requested `UserClaims`:

```csharp
new IdentityResource("roles", "Your roles", [JwtClaimTypes.Role]),
new ApiScope("api1", "My API") { UserClaims = { JwtClaimTypes.Role, "aad_oid" } }
```

```csharp
.AddProfileService<ApplicationProfileService>();   // context.AddRequestedClaims(context.Subject.Claims)
```

## Notes

- Keep the session cookie small. Only map the groups you care about, not all of them. For large or fast-changing sets, store the mapping in your database and load roles in `IProfileService` at token time.
- Key users on `oid` together with the tenant (`tid`) for multi-tenant apps.
- Map external claim types to your internal ones in one place, the callback, so the rest of the system only sees internal types.
