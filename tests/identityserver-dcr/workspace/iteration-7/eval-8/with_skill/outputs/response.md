# Common DCR security mistakes (and fixes)

1. **Unauthenticated `/connect/dcr`** — anyone can register clients. Always:
   ```csharp
   app.MapDynamicClientRegistration().RequireAuthorization("dcr");
   ```
   with a JWT bearer scheme (`Audience = "IdentityServer.Configuration"`, `ValidTypes = ["at+jwt"]`) and a policy requiring `scope = IdentityServer.Configuration`. Protect the credentials of the client that gets that scope (strong secret / private_key_jwt).

2. **Allowing any grant type** — callers registering `client_credentials`, `implicit`, `password`, etc. Restrict in a custom `DynamicClientRegistrationValidator.ValidateGrantTypesAsync` (e.g. only `authorization_code`).

3. **Not enforcing PKCE** — set `client.RequirePkce = true` (and `AllowPlainTextPkce = false`) in `SetClientDefaultsAsync` so requests can't opt out.

4. **Weak redirect URI rules** — allowing `http://`, wildcards, or arbitrary hosts enables code interception/open redirects. Enforce HTTPS in `ValidateRedirectUrisAsync`, optionally allow-list hosts per caller (`context.Caller`).

5. **Generous defaults** — long token lifetimes, offline access, broad scopes. Set short `AccessTokenLifetime`, `AllowOfflineAccess = false`, and restrict allowed scopes to a safe subset.

6. **In-memory stores in production** — registrations lost on restart and inconsistent across nodes. Use `AddClientConfigurationStore()` (EF) or a custom persistent `IClientConfigurationStore`.

7. **Storing client secrets in plaintext** — generated secrets must be persisted hashed; custom stores must not log or store raw secrets.

8. **Trusting software statements blindly** — validate signature against trusted keys from a known issuer, check issuer, lifetime, algorithms; reject unsigned/unknown-issuer statements; prefer statement values over self-asserted metadata. Require a statement if your trust model depends on it.

9. **Separate host misconfiguration** — DCR host writing to a different store than IdentityServer reads, or not validating tokens against the correct `Authority`. Share the same database and authority.

10. **No auditing / rate limiting** — log registrations (caller, client_id), add ASP.NET Core rate limiting on the endpoint, and monitor for abuse.

11. **Licensing/edition surprises** — DCR requires Standard (or legacy Business/Enterprise with new-format key), Advanced or Custom.

## Hardened validator sketch

```csharp
public class HardenedDcrValidator : DynamicClientRegistrationValidator
{
    protected override Task ValidateGrantTypesAsync(DynamicClientRegistrationContext context)
    {
        if (context.Request.GrantTypes.Any(gt => gt != "authorization_code"))
        {
            context.SetError("Grant type not allowed");
            return Task.CompletedTask;
        }
        return base.ValidateGrantTypesAsync(context);
    }

    protected override Task ValidateRedirectUrisAsync(DynamicClientRegistrationContext context)
    {
        if (context.Request.RedirectUris.Any(u =>
                !u.ToString().StartsWith("https://", StringComparison.OrdinalIgnoreCase)))
        {
            context.SetError("Redirect URIs must use HTTPS");
            return Task.CompletedTask;
        }
        return base.ValidateRedirectUrisAsync(context);
    }

    protected override Task SetClientDefaultsAsync(DynamicClientRegistrationContext context)
    {
        var c = context.Client;
        c.RequirePkce = true;
        c.AllowPlainTextPkce = false;
        c.AllowOfflineAccess = false;
        c.AccessTokenLifetime = 300;
        return base.SetClientDefaultsAsync(context);
    }
}

builder.Services.AddIdentityServerConfiguration()
    .AddDynamicClientRegistrationValidator<HardenedDcrValidator>()
    .AddClientConfigurationStore();
```
