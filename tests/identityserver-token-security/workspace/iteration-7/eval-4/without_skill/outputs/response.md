# Pushed Authorization Requests (PAR)

PAR (RFC 9126) lets the client POST authorization parameters to `/connect/par` over an authenticated back channel and receive a `request_uri`, which it then uses at `/connect/authorize`. Parameters can't be tampered with in the browser and stay out of URLs.

## Global settings
```csharp
builder.Services.AddIdentityServer(options =>
{
    options.Endpoints.EnablePushedAuthorizationEndpoint = true; // on by default
    options.PushedAuthorization.Required = true;                 // all clients must use PAR
    options.PushedAuthorization.Lifetime = 300;                  // seconds (5 min)
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);
```

## Per-client override
```csharp
new Client
{
    ClientId = "banking_app",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    ClientSecrets = { new Secret("banking_secret".Sha256()) },
    RedirectUris = { "https://banking.example.com/callback" },
    AllowedScopes = { "openid", "profile", "api1" },

    RequirePushedAuthorization = true,
    PushedAuthorizationLifetime = 900   // 15 minutes, overrides global 300
}
```

## Notes
- With `Required = true` globally, `web_app` must also switch to PAR (or remove the global setting and set `RequirePushedAuthorization` per client).
- PAR requires a confidential client (authenticated at the PAR endpoint).
- Keep the lifetime short; the `request_uri` is one-time use. 15 minutes is long; only use it if the user journey really needs it.
- Discovery advertises `pushed_authorization_request_endpoint` and `require_pushed_authorization_requests`.
- In ASP.NET Core clients, `OpenIdConnectOptions.PushedAuthorizationBehavior = PushedAuthorizationBehavior.Require` (.NET 9+).
