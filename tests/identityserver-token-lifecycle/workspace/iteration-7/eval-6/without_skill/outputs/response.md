# Client claims for `m2m_client`

```csharp
using System.Security.Claims;
using Duende.IdentityServer.Models;

new Client
{
    ClientId = "m2m_client",
    ClientName = "Machine to Machine Client",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    ClientSecrets = { new Secret("m2m_secret".Sha256()) },
    AllowedScopes = { "api1" },

    Claims =
    {
        new ClientClaim("tenant_id", "42"),
        new ClientClaim("department", "billing")
    },
    ClientClaimsPrefix = "",          // default is "client_"
    AlwaysSendClientClaims = true     // only matters for user flows; client credentials always gets them
}
```

The resulting access token contains `"tenant_id": "42"` and `"department": "billing"`. Be aware that removing the prefix means client claims could collide with/impersonate user claim types in other flows; that's fine here since this is a pure client credentials client.
