# Static claims on a client-credentials client without `client_` prefix

```csharp
using System.Security.Claims;
using Duende.IdentityServer.Models;

new Client
{
    ClientId = "billing-service",
    ClientName = "Billing Service",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    ClientSecrets = { new Secret("secret".Sha256()) },
    AllowedScopes = { "api1" },

    Claims =
    {
        new ClientClaim("customer_id", "acme-corp"),
        new ClientClaim("region", "us-east")
    },

    // default is "client_" -> would produce client_customer_id
    ClientClaimsPrefix = "",

    // only matters for user-centric flows; client credentials always gets them
    AlwaysSendClientClaims = true
}
```
Add it to `Config.Clients` alongside the existing clients.

Resulting access token:
```json
{ "client_id": "billing-service", "scope": ["api1"], "customer_id": "acme-corp", "region": "us-east", ... }
```

Notes:
- `Client.Claims` are emitted for client credentials tokens by default; for flows with a user you need `AlwaysSendClientClaims = true`.
- Removing the prefix means a client claim could collide with/spoof a user claim of the same name (e.g. `sub`, `role`) — never use reserved names, and APIs should know these claims come from client config.
- For dynamic values, implement `ICustomTokenRequestValidator` and add to `context.Result.ValidatedRequest.ClientClaims`.
