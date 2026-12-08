# Replacement for `IAuthorizationParametersMessageStore`: Pushed Authorization Requests (PAR)

v8 removed `IAuthorizationParametersMessageStore`. There is no drop-in replacement interface. Large authorization requests are now handled by **Pushed Authorization Requests (PAR, RFC 9126)**.

## Why the change

The v7 store kept authorization parameters on the server so the URL stayed short during login round-trips. PAR solves the same problem in a standard way, and it's more secure too: the client POSTs the parameters to the `/connect/par` endpoint over the back channel, then redirects the browser with only a short `request_uri`.

## Server side

1. Remove the registration and your implementation:
   ```csharp
   // ❌ v7: delete
   services.AddTransient<IAuthorizationParametersMessageStore, MyStore>();
   ```
2. PAR is enabled by default in IdentityServer. You can enforce it globally or per client:
   ```csharp
   builder.Services.AddIdentityServer(options =>
   {
       options.Endpoints.EnablePushedAuthorizationEndpoint = true;
       options.PushedAuthorization.Required = false;          // global
       options.PushedAuthorization.Lifetime = 600;            // seconds
   });

   new Client
   {
       ClientId = "web",
       RequirePushedAuthorization = true,  // require_pushed_authorization_requests
       ...
   };
   ```
3. Pushed requests are stored in the operational store (`PushedAuthorizationRequests` table). Make sure your EF migrations are current. v8 also needs the SAML-table migrations for both DbContexts.

## Client side (ASP.NET Core)

.NET 9 and later OpenIdConnect handlers use PAR automatically when discovery advertises it:

```csharp
.AddOpenIdConnect("oidc", o =>
{
    o.PushedAuthorizationBehavior = PushedAuthorizationBehavior.Require;
});
```

Duende.AccessTokenManagement and BFF also support PAR.

## If you used the store for something other than URL length

If your store did something custom, like persisting state across the login UI, move that logic into your own storage keyed by the `returnUrl` or the authorization context. Make the interaction pages read it through `IIdentityServerInteractionService.GetAuthorizationContextAsync(returnUrl, ct)`.

Note that v8 adds `CancellationToken` to all of these async APIs.
