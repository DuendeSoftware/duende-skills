# Azure AD (Entra ID) external login with claim mapping

## Packages
`Microsoft.AspNetCore.Authentication.OpenIdConnect`

## Program.cs
```csharp
using Duende.IdentityServer;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;

builder.Services.AddAuthentication()
    .AddOpenIdConnect("aad", "Azure AD", options =>
    {
        options.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        options.SignOutScheme = IdentityServerConstants.SignoutScheme;

        options.Authority = $"https://login.microsoftonline.com/{builder.Configuration["AzureAd:TenantId"]}/v2.0";
        options.ClientId = builder.Configuration["AzureAd:ClientId"];
        options.ClientSecret = builder.Configuration["AzureAd:ClientSecret"];
        options.ResponseType = "code";
        options.UsePkce = true;
        options.CallbackPath = "/signin-aad";
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("email");

        options.MapInboundClaims = false;      // keep oid, groups, etc. as-is
        options.GetClaimsFromUserInfoEndpoint = false;
        options.SaveTokens = false;

        options.TokenValidationParameters.NameClaimType = "name";
        options.TokenValidationParameters.RoleClaimType = "role";

        // Claim actions: shape the external principal
        options.ClaimActions.Remove("amr");               // keep amr from being deleted
        options.ClaimActions.DeleteClaim("aio");
        options.ClaimActions.DeleteClaim("uti");
        options.ClaimActions.DeleteClaim("rh");
        options.ClaimActions.MapUniqueJsonKey("preferred_username", "preferred_username");
        options.ClaimActions.MapJsonKey("groups", "groups"); // array -> multiple claims (userinfo/json only)
    });
```
Note: `ClaimActions` apply to JSON from the userinfo endpoint (and Delete actions apply to the final identity). Claims that come in the id_token (like `oid`, `groups`) are mapped reliably in the callback or in `OnTokenValidated`:

```csharp
options.Events.OnTokenValidated = ctx =>
{
    var id = (ClaimsIdentity)ctx.Principal!.Identity!;
    var oid = id.FindFirst("oid")?.Value;
    if (oid is not null) id.AddClaim(new Claim("external_user_id", oid));
    foreach (var g in id.FindAll("groups").ToList())
        id.AddClaim(new Claim("aad_group", g.Value));
    return Task.CompletedTask;
};
```
For `groups` to be in the token, configure "groupMembershipClaims" in the app registration (watch the 200-group overage — then you get `_claim_names` and must call Graph).

## Login callback (ExternalLogin/Callback.cshtml.cs)
```csharp
public async Task<IActionResult> OnGet()
{
    var result = await HttpContext.AuthenticateAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);
    if (!result.Succeeded) throw new Exception("External authentication error");

    var external = result.Principal!;
    var provider = result.Properties!.Items["scheme"]!;

    // Use oid (stable, tenant-scoped) as the external key — not sub (pairwise per app) or email
    var providerUserId = external.FindFirst("oid")?.Value
        ?? external.FindFirst("sub")?.Value
        ?? throw new Exception("Unknown userid");

    var user = _users.FindByExternalProvider(provider, providerUserId)
               ?? AutoProvision(provider, providerUserId, external);

    // Map AAD claims -> internal claim types
    var groupRoleMap = new Dictionary<string, string>
    {
        ["<aad-group-guid-admins>"] = "admin",
        ["<aad-group-guid-billing>"] = "billing"
    };

    var additionalClaims = new List<Claim>();
    var sid = external.FindFirst(JwtClaimTypes.SessionId);
    if (sid != null) additionalClaims.Add(new Claim(JwtClaimTypes.SessionId, sid.Value));

    var props = new AuthenticationProperties();
    var idToken = result.Properties.GetTokenValue("id_token");
    if (idToken != null) props.StoreTokens([new AuthenticationToken { Name = "id_token", Value = idToken }]);

    var isuser = new IdentityServerUser(user.SubjectId)
    {
        DisplayName = user.Username,
        IdentityProvider = provider,
        AdditionalClaims = additionalClaims
    };
    await HttpContext.SignInAsync(isuser, props);
    await HttpContext.SignOutAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);

    var returnUrl = result.Properties.Items["returnUrl"] ?? "~/";
    return Redirect(returnUrl);

    TestUser AutoProvision(string prov, string id, ClaimsPrincipal p)
    {
        var claims = new List<Claim>();
        if (p.FindFirst("name") is { } n) claims.Add(new Claim(JwtClaimTypes.Name, n.Value));
        var email = p.FindFirst("email")?.Value ?? p.FindFirst("preferred_username")?.Value;
        if (email != null) claims.Add(new Claim(JwtClaimTypes.Email, email));
        claims.Add(new Claim("external_user_id", id));
        claims.Add(new Claim("tenant_id", p.FindFirst("tid")?.Value ?? ""));
        foreach (var g in p.FindAll("groups"))
            if (groupRoleMap.TryGetValue(g.Value, out var role))
                claims.Add(new Claim(JwtClaimTypes.Role, role));
        return _users.AutoProvisionUser(prov, id, claims);
    }
}
```
Key point: claims in the session cookie (`AdditionalClaims`) don't flow into tokens by themselves — store mapped claims on the local user and emit them from your `IProfileService`, declaring the claim types (`role`, `tenant_id`, …) in `UserClaims` of identity resources / API scopes.
