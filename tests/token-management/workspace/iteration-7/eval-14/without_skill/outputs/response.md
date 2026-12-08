# Lost dpop_jkt after setting options.Events

**Why:** `AddOpenIdConnectAccessTokenManagement` with DPoP configured hooks into the OIDC handler's events (via its own `IPostConfigureOptions<OpenIdConnectOptions>`) — wrapping `OnRedirectToIdentityProvider` / `OnPushAuthorization` to add `dpop_jkt` and `OnAuthorizationCodeReceived` to add the DPoP proof to the code exchange. When your post-configure does `options.Events = new OpenIdConnectEvents { ... }` (or sets `EventsType`), you **replace** the events object, discarding the library's handlers. With PAR, `dpop_jkt` must go into the pushed request (`OnPushAuthorization`), and if you build the signed request object (JAR) yourself in that event, the param must be inside the JAR, since parameters outside the request object are ignored.

Order also matters: post-configures run in registration order; if yours runs after the library's, it wins.

**Fix:** don't replace `Events`; chain onto the existing delegates, and include `dpop_jkt` in the signed request object.

```csharp
builder.Services.AddOpenIdConnectAccessTokenManagement(o =>
{
    o.DPoPJsonWebKey = DPoPProofKey.Parse(builder.Configuration["DPoP:JsonWebKey"]!);
});

builder.Services.AddOptions<OpenIdConnectOptions>("oidc")
    .PostConfigure<IServiceProvider>((options, sp) =>
    {
        var existingPush = options.Events.OnPushAuthorization;
        options.Events.OnPushAuthorization = async ctx =>
        {
            await existingPush(ctx); // lets the library add dpop_jkt

            // build JAR including all parameters (dpop_jkt included)
            var parameters = ctx.ProtocolMessage.Parameters.ToDictionary(k => k.Key, v => (object)v.Value);
            var jar = sp.GetRequiredService<IJarBuilder>().Create(parameters);
            ctx.ProtocolMessage.Parameters.Clear();
            ctx.ProtocolMessage.ClientId = options.ClientId;
            ctx.ProtocolMessage.SetParameter("request", jar);

            // private_key_jwt for the PAR endpoint
            var assertion = await sp.GetRequiredService<IClientAssertionService>().GetClientAssertionAsync();
            ctx.HandleClientAuthentication();
            ctx.ProtocolMessage.SetParameter("client_assertion_type", assertion!.Type);
            ctx.ProtocolMessage.SetParameter("client_assertion", assertion.Value);
        };

        var existingCode = options.Events.OnAuthorizationCodeReceived;
        options.Events.OnAuthorizationCodeReceived = async ctx =>
        {
            await existingCode(ctx); // keeps DPoP proof on the code exchange
            var assertion = await sp.GetRequiredService<IClientAssertionService>().GetClientAssertionAsync();
            ctx.TokenEndpointRequest!.ClientAssertionType = assertion!.Type;
            ctx.TokenEndpointRequest.ClientAssertion = assertion.Value;
        };
    });
```

Make sure your post-configure is registered **after** `AddOpenIdConnectAccessTokenManagement` so the library's handlers already exist when you capture them. Alternatively use a custom `OpenIdConnectEvents` subclass via `EventsType` that calls `base` and is aware of DPoP — but simply chaining is safest.
