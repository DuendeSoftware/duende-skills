# `department` is in userinfo but not in the id_token

This is very likely expected behavior rather than a bug in your profile service. Your profile service already produces `department`, and the `department` scope or resource is requested, otherwise userinfo wouldn't return it. The id_token is minimal by default.

## Why

For an authorization-code flow, `GetProfileDataAsync` is called up to three times, once per `context.Caller`:

| Caller | Result |
|---|---|
| `ClaimsProviderIdentityToken` | Built with `includeAllIdentityClaims = false`, so only protocol claims (`sub`, `auth_time`, `amr`, `idp`, `sid`…) by default |
| `ClaimsProviderAccessToken` | Access token |
| `UserInfoEndpoint` | All identity claims for the requested identity scopes |

In code flow, IdentityServer leaves identity-resource user claims out of the id_token and expects the client to call userinfo, unless the client has `AlwaysIncludeUserClaimsInIdToken = true`.

## How to diagnose before you change code

1. **Confirm in userinfo.** You've done this: `department` is there, so the resource config and profile service work.
2. **Turn on debug logging** for `Duende.IdentityServer`:
   ```json
   "Logging": { "LogLevel": { "Duende.IdentityServer": "Debug" } }
   ```
   The profile service logs the caller, the requested claim types and the issued claim types. For the `ClaimsProviderIdentityToken` call you'll see `department` isn't in `RequestedClaimTypes`.
3. **Put a breakpoint** in `GetProfileDataAsync`, branch on `context.Caller`, and look at `context.RequestedClaimTypes` for each call.
4. **Check the client side.** Is the web app calling userinfo at all, and are the claims being dropped? With the ASP.NET Core OIDC handler, `ClaimActions` can remove unknown claims, and `MapInboundClaims` renames standard ones.

## The likely fix: have the client use userinfo (recommended)

```csharp
builder.Services.AddAuthentication(...)
    .AddOpenIdConnect("oidc", options =>
    {
        options.Authority = "https://identity.example.com";
        options.ClientId = "web";
        options.ResponseType = "code";
        options.Scope.Add("department_info");   // the identity scope containing "department"

        options.GetClaimsFromUserInfoEndpoint = true;
        options.MapInboundClaims = false;
        options.ClaimActions.MapUniqueJsonKey("department", "department"); // keep the custom claim
        options.SaveTokens = true;
    });
```

`department` then ends up on `User` in the web app, without making the id_token bigger.

## Alternative: put it in the id_token

If the client can't call userinfo:

```csharp
new Client
{
    ClientId = "web",
    AlwaysIncludeUserClaimsInIdToken = true,
    // ...
}
```

Use this sparingly. It makes the id_token larger, keeps profile data in the client until the token expires, and bypasses the freshness userinfo gives you.

## What not to do

Don't rewrite the profile service to force `department` into `IssuedClaims` for the id_token caller. The filtering is working as designed, and the fix belongs in the client config.
