# Same issuer for every space

**Why:** `options.IssuerUri` is a fixed override. When it's set, IdentityServer stops deriving the issuer from the request (host + PathBase). Every space therefore advertises and signs tokens with `https://login.example.com`. Tokens from one tenant would then validate against another tenant's issuer, which breaks isolation.

**Fix:** remove the `IssuerUri` setting and let the issuer come from each space's base URL (`https://login.example.com/t/{space}`).

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    // options.IssuerUri = "https://login.example.com";  // remove
});
```

Also check:
- The space-resolution middleware runs **before** `UseIdentityServer()`, so PathBase is set.
- Behind a proxy, `UseForwardedHeaders` is configured so scheme and host are correct.
- Each client/API is updated to use its own space's authority. Tokens already issued with the old issuer will fail validation, so plan a re-login.
