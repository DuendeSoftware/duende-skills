# Client claims on `m2m_client`

```csharp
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
    ClientClaimsPrefix = ""   // remove default "client_" prefix
},
```

Resulting access token contains:

```json
{ "client_id": "m2m_client", "scope": ["api1"], "tenant_id": "42", "department": "billing" }
```

Notes:
- Client claims are sent in the client credentials flow by default, so `AlwaysSendClientClaims` isn't needed here (set it to `true` only if the client also used user-centric flows).
- Removing the prefix means these could collide with user claims of the same name in other flows — fine for a pure M2M client, but be careful elsewhere. Don't use reserved claim types (`sub`, `client_id`, etc.).
- `ClientClaim` value type defaults to string; pass a `ClaimValueTypes.Integer` value type if you want `tenant_id` serialized as a number.
