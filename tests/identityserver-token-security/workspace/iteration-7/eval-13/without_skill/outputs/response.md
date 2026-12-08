# Limiting private_key_jwt client assertion lifetime

By default IdentityServer accepts any assertion whose `exp` is in the future (plus clock skew) and caches its `jti` for replay detection — a client can send an assertion that lives for hours. You want a cap on how long an assertion may be valid (`exp - iat`).

> I'm not 100% sure of the exact property names introduced in 8.1; verify against the 8.1 release notes. The shape is a global option with a per-client override:

## Global: 60 seconds
```csharp
builder.Services.AddIdentityServer(options =>
{
    options.ClientAssertion.MaxLifetime = TimeSpan.FromSeconds(60);
    options.JwtValidationClockSkew = TimeSpan.FromSeconds(5);
})
    .AddJwtBearerClientAuthentication()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);
```

## Per-client override: 5 minutes for the legacy client
```csharp
new Client
{
    ClientId = "legacy_client",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    ClientSecrets =
    {
        new Secret { Type = IdentityServerConstants.SecretTypes.JsonWebKey, Value = legacyJwk }
    },
    AllowedScopes = { "api1" },
    ClientAssertionMaxLifetime = TimeSpan.FromMinutes(5)
}
```

## If your version lacks these options
Implement it yourself by decorating the JWT client assertion validator:

```csharp
public class LifetimeLimitingValidator(PrivateKeyJwtSecretValidator inner) : ISecretValidator
{
    public async Task<SecretValidationResult> ValidateAsync(IEnumerable<Secret> secrets, ParsedSecret parsed)
    {
        if (parsed.Type == IdentityServerConstants.ParsedSecretTypes.JwtBearer)
        {
            var jwt = new JsonWebToken((string)parsed.Credential);
            var max = secrets.Any() && parsed.Id == "legacy_client"
                ? TimeSpan.FromMinutes(5) : TimeSpan.FromSeconds(60);
            if (jwt.ValidTo - jwt.IssuedAt > max) return new SecretValidationResult { Success = false };
        }
        return await inner.ValidateAsync(secrets, parsed);
    }
}
```
(Store the per-client value in `Client.Properties` rather than hard-coding.)

## Notes
- Assertions must include `iat`; reject those without it when a limit is enforced.
- Clients must generate a fresh assertion per request (most libraries do).
- Keep clocks NTP-synced; 60 s is tight.
- Plan to bring the legacy client down to 60 s and remove the override.
