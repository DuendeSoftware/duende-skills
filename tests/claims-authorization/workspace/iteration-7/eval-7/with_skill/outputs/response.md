# Static client claims for `billing-service`, without the `client_` prefix

Client claims are static claims on the `Client` definition and go into the access token. For the client credentials flow they are sent by default. IdentityServer normally prefixes them with `client_` so they can't collide with user claims. Setting `ClientClaimsPrefix = ""` turns that off.

```csharp
public static IEnumerable<ApiScope> ApiScopes =>
[
    new ApiScope("api1", "My API"),
    new ApiScope("billing.api", "Billing API")
];

public static IEnumerable<Client> Clients =>
[
    // ...existing clients...

    new Client
    {
        ClientId = "billing-service",
        ClientName = "Billing Service",
        AllowedGrantTypes = GrantTypes.ClientCredentials,
        ClientSecrets = { new Secret("secret".Sha256()) },
        AllowedScopes = { "billing.api" },

        Claims =
        {
            new ClientClaim("customer_id", "acme-corp"),
            new ClientClaim("region", "us-east"),
        },

        // Emit "customer_id"/"region" instead of "client_customer_id"/"client_region"
        ClientClaimsPrefix = ""
    }
];
```

The resulting access token:

```json
{
  "iss": "https://localhost:5001",
  "aud": "https://localhost:5001/resources",
  "client_id": "billing-service",
  "scope": ["billing.api"],
  "customer_id": "acme-corp",
  "region": "us-east",
  ...
}
```

## Notes

- **Collision risk.** With an empty prefix, the claims share a namespace with user and protocol claims. That's safe here because client credentials tokens have no user. Avoid names like `sub` or `role` unless you mean them. A user-centric flow could emit claims with the same names from the profile service.
- **Other flows.** Client claims are only sent for client credentials by default. For user flows, set `AlwaysSendClientClaims = true`.
- **No `UserClaims` needed.** Client claims don't go through `RequestedClaimTypes`, so you don't need to list them on the scope.
- **Typed values.** For non-string values, use `new ClientClaim("max_invoices", "100", ClaimValueTypes.Integer64)`.
- **Dynamic values.** If the values come from a database at runtime, implement `ICustomTokenRequestValidator` and add to `context.Result.ValidatedRequest.ClientClaims`. Register it with `AddCustomTokenRequestValidator<T>()`.
- **The API.** Set `MapInboundClaims = false` and read the claims with `User.FindFirstValue("customer_id")`.
