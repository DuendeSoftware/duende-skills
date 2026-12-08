# SAML Single Logout (SLO) in Duende IdentityServer

## How it works
Duende uses **front-channel logout with iframes**, not a sequential redirect chain:

1. An SP sends a `LogoutRequest` (HTTP-Redirect) to `/Saml2/SLO`.
2. IdentityServer validates it (its signature is checked against the SP's registered certificate) and ends the local session.
3. The logout page renders **hidden iframes**. Each one sends a `LogoutRequest` to every *other* SP that has an active session for the user. These are tracked in `ISamlLogoutSessionStore`.
4. The SPs reply with `LogoutResponse`s to `/Saml2/SLO/Callback`.
5. IdentityServer sends the final `LogoutResponse` back to the SP that started the logout. Logouts started at the IdP (from your logout page) also notify SAML SPs through the iframes.

Things to keep in mind:
- **Partial logout is normal.** An SP that's down, slow, or blocks iframe content (third-party cookies, `X-Frame-Options`/CSP `frame-ancestors`) won't respond. This isn't an error.
- The user has to stay on the logout page until the iframes finish.
- Short SP session lifetimes are your fallback.
- With multiple nodes, back `ISamlLogoutSessionStore` with a shared store. `AddOperationalStore()` registers EF implementations, or use Redis. Otherwise SP session tracking is lost between nodes.

## SP registration

```csharp
new SamlServiceProvider
{
    EntityId = "https://app.example.com",
    DisplayName = "App",
    AssertionConsumerServiceUrls =
    [
        new IndexedEndpoint { Location = "https://app.example.com/saml/acs", Binding = SamlBinding.HttpPost, Index = 0, IsDefault = true }
    ],
    AllowedScopes = ["openid", "profile", "email"],

    // SLO endpoint: only HTTP-Redirect is supported
    SingleLogoutServiceUrls =
    [
        new SamlEndpointType
        {
            Location = "https://app.example.com/saml/slo",
            Binding = SamlBinding.HttpRedirect
        }
    ],

    // Needed to validate the SP's signed LogoutRequests/LogoutResponses
    Certificates =
    [
        new ServiceProviderCertificate { Certificate = appSigningCert, Use = KeyUse.Signing }
    ],
    RequireSignedLogoutResponses = true   // per-SP override of SamlOptions.RequireSignedLogoutResponses (default true)
}
```

⚠️ If you register an `HttpPost` SLO endpoint (common when migrating from RSK), it loads fine but SLO is **silently skipped** for that SP. You'll see the debug log "Skipping SAML logout for SP with unsupported binding". Use `HttpRedirect`.

## Global options

```csharp
.AddSaml(saml =>
{
    saml.RequireSignedLogoutResponses = true;
    // saml.LogoutSessionLifetime = ...;
    // saml.Endpoints.SingleLogoutServicePath = "/Saml2/SLO";
})
```

## Hooks
- `ISamlLogoutNotificationService`: choose which SPs get notified. Register it **after** `AddSaml()`, because `AddSaml()` replaces it.
- `ISaml2SloResponseGenerator`: customize the final `LogoutResponse` (success vs. partial).
- `ILogoutRequestValidator`: custom authorization rules for incoming LogoutRequests.
- `ISaml2FrontChannelLogoutRequestBuilder`: customize the outgoing LogoutRequest.

Your logout page should render the iframe/front-channel logout content, as the standard IdentityServer `LoggedOut` page does, and give it time to complete before redirecting.
