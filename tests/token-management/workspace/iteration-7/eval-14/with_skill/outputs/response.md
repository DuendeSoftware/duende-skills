# Why `dpop_jkt` disappears, and how to fix it

## Cause
`AddOpenIdConnectAccessTokenManagement` registers an `IConfigureNamedOptions<OpenIdConnectOptions>` that **wraps** these OIDC events:

| Event | What the library does |
|---|---|
| `OnRedirectToIdentityProvider` | adds `dpop_jkt` and stores the DPoP key in the auth properties |
| `OnAuthorizationCodeReceived` | provides the DPoP key for the code exchange and adds the client assertion |
| `OnTokenValidated` | DPoP key handling |
| `OnPushAuthorization` | adds the client assertion to the PAR request (.NET 9+) |

Your `IPostConfigureOptions` runs **after** the library's configuration. Assigning `options.Events = new OpenIdConnectEvents { ... }`, or replacing individual handlers, throws away the library's handlers. So `dpop_jkt` is never added, and the code isn't exchanged with the DPoP key.

Also **never use `options.EventsType`**. ASP.NET Core then resolves that type instead of `Events`, which silently removes every library handler. Sign-in still "works", but without DPoP.

## Fix: wrap the existing handlers instead of replacing them
With PAR (.NET 9+), sign the JAR in `OnPushAuthorization` **before** calling the library's handler. That way `dpop_jkt` (added earlier in `OnRedirectToIdentityProvider`) is inside the signed request, and the library then adds the `private_key_jwt` client assertion to the PAR call.

```csharp
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.Extensions.Options;

public sealed class JarPostConfigure(IJarSigner jarSigner) : IPostConfigureOptions<OpenIdConnectOptions>
{
    public void PostConfigure(string? name, OpenIdConnectOptions options)
    {
        if (name != "oidc") return;

        // keep the existing Events instance and its handlers
        var events = options.Events ??= new OpenIdConnectEvents();

        var existingRedirect = events.OnRedirectToIdentityProvider;
        events.OnRedirectToIdentityProvider = async ctx =>
        {
            await existingRedirect(ctx);   // library adds dpop_jkt
            // your own redirect logic here (don't sign here when PAR is used)
        };

        var existingPush = events.OnPushAuthorization;
        events.OnPushAuthorization = async ctx =>
        {
            // 1) sign ALL parameters (including dpop_jkt) into a request object (JAR)
            var request = jarSigner.CreateRequestObject(ctx.ProtocolMessage.Parameters);
            var clientId = ctx.ProtocolMessage.ClientId;
            ctx.ProtocolMessage.Parameters.Clear();
            ctx.ProtocolMessage.ClientId = clientId;
            ctx.ProtocolMessage.SetParameter("request", request);

            // 2) then let the library add the client assertion to the PAR request
            await existingPush(ctx);
        };

        var existingCode = events.OnAuthorizationCodeReceived;
        events.OnAuthorizationCodeReceived = async ctx =>
        {
            // your logic
            await existingCode(ctx);       // DPoP key + client assertion for the code exchange
        };
    }
}

builder.Services.AddSingleton<IPostConfigureOptions<OpenIdConnectOptions>, JarPostConfigure>();
builder.Services.AddOpenIdConnectAccessTokenManagement(o =>
{
    o.DPoPJsonWebKey = DPoPProofKey.Parse(builder.Configuration["DPoP:JsonWebKey"]!); // persisted key
});
```

## Without PAR
Sign in `OnRedirectToIdentityProvider` **after** calling the library's handler, so `dpop_jkt` is already there. Sign all parameters and keep `client_id` and `redirect_uri` outside the request object.

Only do this when PAR isn't actually in use. With `PushedAuthorizationBehavior.UseIfAvailable`, the handler falls back to a redirect when discovery doesn't list a PAR endpoint.

## Notes
- The library adds the `IClientAssertionService` assertion to the code exchange and to PAR, but it does **not** create JAR request objects. Signing them is your job.
- Load the DPoP key from stable storage. Don't generate it at startup.
- To confirm the fix, check that `dpop_jkt` is in the (signed) PAR request and that the token response has `token_type = DPoP`.
