# Common DCR security mistakes (and fixes)

1. **Unauthenticated `/connect/dcr`.** Open registration lets anyone mint clients. Always `app.MapDynamicClientRegistration().RequireAuthorization("dcr")` with JWT bearer (`Authority`, `Audience = "IdentityServer.Configuration"`, `ValidTypes = ["at+jwt"]`) and a policy requiring the `IdentityServer.Configuration` scope.

2. **Allowing any grant type.** Don't let dynamic clients pick `client_credentials`, `password`, implicit etc. Override `SetGrantTypesAsync` in a `DynamicClientRegistrationValidator` subclass to allow only `authorization_code`.

3. **Not enforcing PKCE.** Set `context.Client.RequirePkce = true` (and `AllowPlainTextPkce = false`) after base processing so requests can't opt out.

4. **Weak redirect URI validation.** Require HTTPS (override `SetRedirectUrisAsync`), reject wildcards/HTTP, consider allow-listing hosts.

5. **Over-broad scopes.** Override `SetScopesAsync` / `SetDefaultScopes` to restrict which scopes dynamic clients may request; never grant admin scopes like `IdentityServer.Configuration`.

6. **Generous token settings.** Use short `AccessTokenLifetime`, `AllowOfflineAccess = false` unless needed (`SetAccessTokenProperties`).

7. **Untrusted software statements.** Validate the signature against keys of a known, trusted issuer only, check `iss` and lifetime; reject requests without one if your trust model requires it (`ValidateSoftwareStatementAsync`). Never trust keys embedded in the statement.

8. **In-memory stores in production.** Registrations vanish on restart and aren't shared across nodes. Use `AddClientConfigurationStore()` (EF) or a persistent custom `IClientConfigurationStore`.

9. **Plaintext secrets.** Generated client secrets must be stored hashed in your store; never log them.

10. **Separate host misconfig.** A separate DCR host must write to the same database IdentityServer reads, and validate tokens from the right authority/audience.

11. **No HTTPS / no rate limiting / no auditing.** Enforce HTTPS + HSTS, apply rate limiting to `/connect/dcr`, and log who (`context.Caller`) registered what.

12. **Licensing assumptions.** DCR needs Standard edition or higher; Community Edition doesn't support it.

Hardened validator example:

```csharp
public class HardenedDcrValidator : DynamicClientRegistrationValidator
{
    public HardenedDcrValidator(IdentityServerConfigurationOptions o, ILogger<DynamicClientRegistrationValidator> l) : base(o, l) { }

    protected override async Task<IStepResult> SetGrantTypesAsync(DynamicClientRegistrationContext ctx)
    {
        if (ctx.Request.GrantTypes?.Any(g => g != "authorization_code") == true)
            return await StepResult.Failure("Grant type not allowed");
        return await base.SetGrantTypesAsync(ctx);
    }

    protected override async Task<IStepResult> SetRedirectUrisAsync(DynamicClientRegistrationContext ctx)
    {
        if (ctx.Request.RedirectUris?.Any(u => u.Scheme != Uri.UriSchemeHttps) == true)
            return await StepResult.Failure("Redirect URIs must use HTTPS");
        return await base.SetRedirectUrisAsync(ctx);
    }

    protected override async Task<IStepResult> SetAccessTokenProperties(DynamicClientRegistrationContext ctx)
    {
        var r = await base.SetAccessTokenProperties(ctx);
        if (r is not SuccessfulStep) return r;
        ctx.Client.RequirePkce = true;
        ctx.Client.AllowOfflineAccess = false;
        ctx.Client.AccessTokenLifetime = 300;
        return r;
    }
}

builder.Services.AddTransient<IDynamicClientRegistrationValidator, HardenedDcrValidator>();
```
