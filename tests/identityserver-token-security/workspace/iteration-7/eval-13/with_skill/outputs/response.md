# Limiting private_key_jwt assertion lifetime (IdentityServer 8.1)

IdentityServer 8.1 adds a **maximum client assertion lifetime**.

## Global limit: 60 seconds

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.MaxPrivateKeyJwtLifetime = 60;   // seconds; default null = no limit
    })
    .AddInMemoryClients(Config.Clients)
    .AddJwtBearerClientAuthentication();
```

## Per-client override: 5 minutes for the legacy client

```csharp
new Client
{
    ClientId = "legacy_client",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    ClientSecrets =
    {
        new Secret
        {
            Type = IdentityServerConstants.SecretTypes.JsonWebKey,
            Value = legacyClientPublicJwk
        }
    },
    AllowedScopes = { "api1" },

    MaxPrivateKeyJwtLifetime = 300    // overrides the global 60 s for this client only
}
```

If you use the EF Core configuration store, this is a new column on the client entity, so add a migration.

## How it behaves

- It checks how far **`exp` is in the future**, compared to now. If `exp` is more than N seconds away, client authentication fails with **`invalid_client`**.
- **No clock skew** is added to this check, and `iat`/`nbf` are **not** used. Clients with a small clock drift that set `exp = now + 60` may be rejected. Have clients use a slightly shorter lifetime (e.g. 50–55 s) or keep their clocks synced with NTP.
- The per-client value **overrides** the global one in either direction (tighter or looser), which is what you need for the legacy client.
- The global value also applies to **API resource** assertions at the introspection endpoint. API resources have no per-resource override and always use the global value.
- **Validation:** a value `<= 0` is invalid. The global option throws when options are first resolved (at startup or on first use). A client with `<= 0` fails client validation.
- **Custom validators:** if you decorate or replace `ISecretValidator` / `ISecretsListValidator`, pass the `SecretValidationContext` through to the inner `ValidateAsync` overload. Otherwise the per-client value isn't seen and only the global limit applies.

## Rollout tips

1. Check what lifetimes your clients currently use (many libraries default to 5 minutes or more), and update them to ≤ 60 s before you deploy.
2. Deploy with the global 60 s and the override on `legacy_client`.
3. Watch for `invalid_client` failures, then plan to remove the legacy override.
4. Together with `jti` replay protection, short assertion lifetimes reduce the risk of a leaked assertion being reused.
