# Protecting local APIs in the IdentityServer host

Duende IdentityServer has built-in local API authentication that validates tokens in-process (no discovery/JWKS/introspection HTTP calls), supporting both JWT and reference tokens.

## 1. Register a scope/resource for the local API
```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(new[] { new ApiScope(IdentityServerConstants.LocalApi.ScopeName) }) // "IdentityServerApi"
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "local-client",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedScopes = { IdentityServerConstants.LocalApi.ScopeName }
        }
    });
```

## 2. Add local API authentication
```csharp
builder.Services.AddLocalApiAuthentication();
// registers scheme IdentityServerConstants.LocalApi.AuthenticationScheme
// and policy IdentityServerConstants.LocalApi.PolicyName (requires the IdentityServerApi scope)
```

Optionally transform claims:
```csharp
builder.Services.AddLocalApiAuthentication(principal =>
{
    principal.Identities.First().AddClaim(new Claim("extra", "value"));
    return Task.FromResult(principal);
});
```

## 3. Protect endpoints
```csharp
[Route("localApi")]
[Authorize(LocalApi.PolicyName)]
public class LocalApiController : ControllerBase
{
    public IActionResult Get() => Ok(User.Claims.Select(c => new { c.Type, c.Value }));
}
```
Minimal API:
```csharp
app.MapGet("/localApi", (ClaimsPrincipal u) => Results.Ok(u.Claims.Select(c => new { c.Type, c.Value })))
   .RequireAuthorization(IdentityServerConstants.LocalApi.PolicyName);
```

## Notes
- Use a custom scope name with `AddLocalApi("my-scheme", o => o.ExpectedScope = "myscope")` and your own policy if needed.
- Don't let the IdentityServer cookie authenticate the API: the policy is bound to the local API scheme, so cookies aren't accepted (CSRF safety).
- Pipeline order: `UseIdentityServer()` (includes authentication) then `UseAuthorization()`.
