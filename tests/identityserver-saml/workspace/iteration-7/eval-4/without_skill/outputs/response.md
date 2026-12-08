# SAML Single Logout (SLO) in Duende IdentityServer

## How it works

1. **SP-initiated:** the SP sends a `<LogoutRequest>` (Redirect or POST binding, signed) to the IdP's SLO endpoint (for example `/saml/slo`).
2. IdentityServer validates the request (issuer, signature, NameID/SessionIndex) and ends the user's IdentityServer session, usually through your Logout page and the logout context.
3. IdentityServer then notifies the **other** session participants:
   - other SAML SPs get a `<LogoutRequest>` (front-channel, typically through iframes or redirects on the logged-out page);
   - OIDC clients get front-channel or back-channel logout.
4. IdentityServer sends a `<LogoutResponse>` back to the initiating SP's SLO response URL.
5. **IdP-initiated:** a user who logs out at IdentityServer triggers step 3 for every SP they signed in to during the session.

For this to work, IdentityServer must track which SPs took part in the session. It records them as SAML SSO happens, together with the `SessionIndex` it issues in each assertion.

## SP registration

```csharp
new SamlServiceProvider
{
    EntityId = "https://crm.contoso.com",
    AssertionConsumerServiceUrls = { new SamlEndpoint { Location = "https://crm.contoso.com/saml/acs", Binding = SamlBindings.HttpPost } },

    SingleLogoutServiceUrls =
    {
        new SamlEndpoint
        {
            Location = "https://crm.contoso.com/saml/slo",
            ResponseLocation = "https://crm.contoso.com/saml/slo-response", // optional
            Binding = SamlBindings.HttpRedirect
        }
    },

    // Needed to verify signed LogoutRequests/Responses from the SP
    SigningCertificates = { spSigningCert },
    RequireSignedLogoutRequests = true,
}
```

## Also needed

- Your **Logout page** must use `IIdentityServerInteractionService.GetLogoutContextAsync(logoutId)` and render the sign-out iframe (`SignOutIFrameUrl`), so SAML and OIDC front-channel notifications run, and then redirect to `PostLogoutRedirectUri`.
- The IdP signing certificate must be published in metadata, so SPs can validate your LogoutRequests.
- **Server-side sessions** (`AddServerSideSessions()`) are recommended. They help track participants and make back-channel or admin-triggered logout possible.
- On multiple nodes, the session participant data and data protection keys must be shared.
- To hook in custom behavior (auditing, extra notifications), use `ISamlLogoutNotificationService` or similar, registered after `AddSaml()`.
- Front-channel SLO depends on browser third-party cookies. Expect some SPs to miss the notification, and keep SP sessions short.
