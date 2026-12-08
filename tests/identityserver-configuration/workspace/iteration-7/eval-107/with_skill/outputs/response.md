# Zero-downtime secret rotation for `payment-gateway`

IdentityServer accepts **any** of the secrets in `ClientSecrets`, so you rotate by temporarily having two valid secrets. Use `Expiration` to automatically retire the old one.

## Program.cs

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);
var cfg = builder.Configuration;

builder.Services.AddIdentityServer(options =>
{
    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;
})
    .AddInMemoryApiScopes(new[] { new ApiScope("payments") })
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "payment-gateway",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            AllowedScopes = { "payments" },

            ClientSecrets =
            {
                // New secret (hash from config/vault)
                new Secret(cfg["Clients:PaymentGateway:Secrets:New"])
                {
                    Description = "2026-12 secret"
                },
                // Old secret – still valid during the transition window
                new Secret(cfg["Clients:PaymentGateway:Secrets:Old"])
                {
                    Description = "2026-06 secret (retiring)",
                    Expiration = new DateTime(2027, 1, 15, 0, 0, 0, DateTimeKind.Utc)
                }
            }
        }
    });

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Store the **SHA-256 (Base64) hashes** in configuration/Key Vault — never plaintext secrets in source.

## Rollover process

1. **Add** – generate a new high-entropy secret, store its hash, and deploy IdentityServer with *both* secrets (optionally put an `Expiration` on the old one). Both are accepted now.
2. **Switch** – update the payment-gateway service (vault/config) to use the new secret and deploy it. No downtime: old and new instances both authenticate successfully.
3. **Verify** – watch logs/events (`TokenIssuedSuccessEvent`, `ClientAuthenticationFailureEvent`) to confirm nothing still uses the old secret.
4. **Remove** – delete the old secret from `ClientSecrets` (or let `Expiration` disable it) and redeploy.
5. Repeat on a regular schedule.

## Notes

- Expired secrets are ignored by the secret validator, giving a hard cut-off even if you forget step 4.
- Existing access tokens remain valid until they expire; rotation only affects new token requests.
- With an EF/Duende Storage-backed client store, you can add/remove secrets at runtime (mind client-store caching expiration).
- For a payment system, consider asymmetric credentials (`private_key_jwt` or mTLS); rollover works the same way with two certificates/JWKs.
