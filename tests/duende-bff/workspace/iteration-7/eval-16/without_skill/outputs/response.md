# Duende.BFF 4.3.1: Cookie header no longer forwarded

## What changed
This is a security hardening change. BFF's proxy (the YARP integration and remote API endpoints) now **strips the browser's `Cookie` header** from requests it forwards upstream.

The BFF session cookie and the other first-party cookies of your BFF host belong to the BFF. Forwarding them to a remote API leaked the session cookie, and possibly the encrypted tokens it contains, to a downstream service. BFF is designed so that remote APIs authenticate with the **access token** (`Authorization: Bearer`) that BFF attaches, not with cookies.

Your API returns 401 because it was relying on the cookie, either the BFF cookie or one shared from the same domain.

## How to handle it
1. **Recommended: use token-based authentication on the remote API.** Make the API validate JWT bearer tokens, then require a token on the route:

   ```csharp
   app.MapRemoteBffApiEndpoint("/api/orders", new Uri("https://orders.example.com"))
      .WithAccessToken(RequiredTokenType.User);
   ```

   For YARP:

   ```csharp
   new RouteConfig { RouteId = "orders", ClusterId = "orders",
       Match = new() { Path = "/api/orders/{**catch-all}" } }
       .WithAccessToken(RequiredTokenType.User)
       .WithAntiforgeryCheck();
   ```

   On the API:

   ```csharp
   builder.Services.AddAuthentication("Bearer")
       .AddJwtBearer(o =>
       {
           o.Authority = "https://idp.example.com";
           o.Audience = "orders";
       });
   ```

2. **If a legacy API really needs a specific cookie:** add it back explicitly with a request transform. Use a value the BFF controls, such as a dedicated value or one taken from server state, rather than the raw browser header. Ideally don't forward the BFF auth cookie. Note that BFF's own transform may run after yours and remove it again, so it has to be added in the BFF transform pipeline. Check the 4.3.x release notes for the opt-out/customization hook, which customizes the default BFF YARP transform.

3. **Fixing the 401s:** make sure the route actually requires a token. In 4.x an anonymous/`None` route sends no `Authorization` header. If it's `Optional`, make sure the user is signed in.

Pinning to 4.3.0 is a short-term workaround only. Moving to bearer tokens is the intended model.
