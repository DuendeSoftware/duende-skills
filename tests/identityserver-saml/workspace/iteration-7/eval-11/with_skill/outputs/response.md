# Duende Storage extended properties on SAML SPs

**Short answer: you can store it, but it won't reach the assertion pipeline on its own.**

With Duende Storage (`AddStorage(...)` + `AddConfigurationStorage()`), `ISamlServiceProviderAdmin` manages SPs as `SamlServiceProviderConfiguration`. You can attach data-extension properties like `owner_team`. But data-extension properties are **admin-only metadata**: they are **not projected onto the runtime `SamlServiceProvider`** that `ISamlServiceProviderStore` returns. The SSO response generator never sees `owner_team`.

So it's fine for ownership, reporting, or admin UI filtering. Using it while building assertions needs extra work.

## Options to use it at runtime

### 1. Decorate the store and project the value yourself
Wrap the storage-backed `ISamlServiceProviderStore`, look up the extension via the admin API, and put it somewhere the runtime model carries, such as `ClaimMappings`/`Description`. Or keep a side lookup that your generator uses:

```csharp
public sealed class OwnerTeamLookup(ISamlServiceProviderAdmin admin, HybridCache cache)
{
    public ValueTask<string?> GetAsync(string entityId, CancellationToken ct) =>
        cache.GetOrCreateAsync($"saml-owner:{entityId}", async token =>
        {
            var cfg = await admin.GetAsync(entityId, token);   // exact API per Duende Storage docs
            return cfg?.Extensions?.GetValueOrDefault("owner_team")?.ToString();
        }, cancellationToken: ct);
}
```

### 2. Add it to the assertion
Do this through your `IProfileService`, which is the simplest approach: detect the SAML request and add a claim that's mapped to an attribute:

```csharp
public class SamlProfileService(OwnerTeamLookup lookup, /* inner */ IProfileService inner) : IProfileService
{
    public async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        await inner.GetProfileDataAsync(context);
        // context.Client.ClientId is the SP entity ID for SAML requests
        var team = await lookup.GetAsync(context.Client.ClientId, CancellationToken.None);
        if (team is not null && context.RequestedClaimTypes.Contains("owner_team"))
            context.IssuedClaims.Add(new Claim("owner_team", team));
    }
    public Task IsActiveAsync(IsActiveContext context) => inner.IsActiveAsync(context);
}
```

Then make `owner_team` a claim type of an identity resource in the SP's `AllowedScopes`, and map it in `ClaimMappings` (`["owner_team"] = "urn:example:owner_team"`). The pipeline is AllowedScopes → RequestedClaimTypes → ClaimMappings. Or use a custom `ISaml2SsoResponseGenerator` for full control.

### 3. Model it natively
If the value really belongs in the assertion, express it as a normal claim plus a mapping, instead of SP metadata.

## Program.cs sketch

```csharp
builder.Services.AddIdentityServer(options => options.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources) // add IdentityResource("org", ["owner_team"])
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddSaml()
    .AddProfileService<SamlProfileService>();

builder.Services.AddStorage(/* ... */).AddConfigurationStorage().AddOperationalStorage();
builder.Services.AddSingleton<OwnerTeamLookup>();
```

Duende Storage is in preview. Check the `identityserver-duende-storage` docs for the exact admin and extension API shapes.
