# Debugging 401s with JWT bearer + IdentityServer

## First: get the real reason

```csharp
.AddJwtBearer("Bearer", options =>
{
    options.Events = new JwtBearerEvents
    {
        OnAuthenticationFailed = ctx =>
        {
            ctx.HttpContext.RequestServices.GetRequiredService<ILogger<Program>>()
                .LogError(ctx.Exception, "JWT validation failed");
            return Task.CompletedTask;
        }
    };
});
```

Also set `"Microsoft.AspNetCore.Authentication": "Debug"` in logging, and check the `WWW-Authenticate` response header (`error_description` tells you e.g. "The audience 'x' is invalid"). Decode the token at jwt.ms (never paste production tokens into third-party sites).

## Common pitfalls

1. **Audience mismatch** — `options.Audience` must equal the `ApiResource` name. If the client only requested an `ApiScope` not attached to any `ApiResource`, the token has no `aud` for your API (only `https://identity.example.com/resources` if `EmitStaticAudienceClaim`). Fix: add the scope to `new ApiResource("api1") { Scopes = { "api1.read" } }` or set `ValidAudiences` accordingly.
2. **`typ` header mismatch** — with `ValidTypes = ["at+jwt"]` (which you *should* keep, to prevent JWT confusion), presenting an id_token or a token whose type was customized via `AccessTokenJwtType` fails. Make sure the client sends the *access* token.
3. **Issuer mismatch** — `Authority` must match the token `iss` exactly (scheme, host, port, path, trailing slash). Common behind reverse proxies/containers where IdentityServer sees an internal hostname; set `IssuerUri` or fix forwarded headers.
4. **Discovery/JWKS unreachable** — the API must reach `{Authority}/.well-known/openid-configuration`. TLS cert errors, `RequireHttpsMetadata` with an http authority in dev, Docker networking, etc. → signature key not found (`IDX10500/IDX10503`).
5. **Signing key rotation / mismatched keys** — multiple IdentityServer instances with different keys, or dev-signing keys regenerated. Use shared, persisted key management.
6. **Clock skew / expiry** — token expired or `nbf` in the future; default skew is 5 min.
7. **Reference token sent to a JWT handler** — opaque tokens (no dots) can't be validated by `AddJwtBearer`. Use `AddOAuth2Introspection` or `Selector.ForwardReferenceToken("introspection")`.
8. **DPoP tokens** — `Authorization: DPoP ...` won't be accepted by plain JWT bearer; use `ConfigureDPoPTokensForScheme` (+ keyed HybridCache).
9. **Middleware order / scheme** — `UseAuthentication()` before `UseAuthorization()`, after `UseRouting()`; default scheme name must match the one used in `AddJwtBearer`/`[Authorize(AuthenticationSchemes=...)]`.
10. **Wrong header format** — must be `Authorization: Bearer <token>`.
11. **403 vs 401** — if you get 403 the token is valid but policy fails, often because scopes are emitted space-delimited (`EmitScopesAsSpaceDelimitedStringInJwt`); normalize with an `IClaimsTransformation`.

## Recommended baseline

```csharp
builder.Services.AddAuthentication("Bearer")
    .AddJwtBearer("Bearer", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "api1";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });
```
