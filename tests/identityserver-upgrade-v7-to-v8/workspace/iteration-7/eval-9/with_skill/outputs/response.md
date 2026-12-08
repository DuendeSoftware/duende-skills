# `IProfileService` in v8: `Client` → `Application`, plus SAML callers

## The compile change

In v8, **both `ProfileDataRequestContext` and `IsActiveContext`** replace `Client Client` with **`IConnectedApplication? Application`**. The reason is that the profile service can now run for SAML service providers as well as OIDC clients. `Client` and `SamlServiceProvider` both implement `IConnectedApplication`. The interface exposes:
- `Identifier`: the client ID for OIDC, or the entity ID for SAML
- `DisplayName`
- `Enabled`

Both methods also take a `CancellationToken` now. All async service interfaces gained one in v8.

```csharp
// ❌ v7
public Task GetProfileDataAsync(ProfileDataRequestContext context)
{
    var clientId = context.Client.ClientId;
    ...
}
public Task IsActiveAsync(IsActiveContext context)
{
    var clientId = context.Client.ClientId;
    ...
}

// ✅ v8
public class ProfileService : IProfileService
{
    public async Task GetProfileDataAsync(ProfileDataRequestContext context, CancellationToken ct)
    {
        var appId = context.Application?.Identifier;   // nullable!

        switch (context.Application)
        {
            case Client client:
                // OIDC-only members: client.Properties, client.AllowedGrantTypes, ...
                break;
            case SamlServiceProvider sp:
                // SAML service provider: issue the attributes the SP expects
                break;
        }

        context.IssuedClaims.AddRange(
            context.Subject.Claims.Where(c => context.RequestedClaimTypes.Contains(c.Type)));
    }

    public async Task IsActiveAsync(IsActiveContext context, CancellationToken ct)
    {
        var appId = context.Application?.Identifier;

        if (context.Caller == IdentityServerConstants.ProfileIsActiveCallers.SamlSsoEndpoint)
        {
            // new in v8: called from the SAML SSO endpoint
        }

        context.IsActive = await _users.IsActiveAsync(context.Subject.GetSubjectId(), ct);
    }
}
```

## New runtime case to handle

- **SAML requests.** If you enable SAML, your profile service is called for SAML service providers too. `context.Application` will then be a `SamlServiceProvider`, not a `Client`. **Don't cast it to `Client` without checking** (`(Client)context.Application`), or it will throw an `InvalidCastException` at runtime. Pattern-match with `is Client client` instead.
- In `IsActiveAsync`, SAML calls arrive with `context.Caller == IdentityServerConstants.ProfileIsActiveCallers.SamlSsoEndpoint`. Branch on it if your logic depends on the caller.
- `Application` is nullable, so use `?.` and handle `null` (for example, fall back to the default behavior).
- If any lookup is keyed on a client ID, remember that for SAML `Identifier` is an entity ID (often a URL).

## Related changes in the same project

Target `net10.0` and the latest stable 8.x packages. Run both EF migrations, which add the SAML tables. Add a `ct` and `GetAllClientsAsync` to `CustomClientStore`, replace `IClock` with `TimeProvider`, and replace `ICache<Client>` with a keyed `HybridCache` (`"ConfigurationStoreCache"`).
