# Extended properties on SAML service providers with Duende Storage

Short answer: **probably not out of the box. Check this before you rely on it.**

Duende's storage layer (EF Core configuration store or Duende Storage) persists the SAML service provider model. Whether arbitrary extended properties (such as a `Properties` dictionary, like the one OIDC `Client.Properties` has) are stored and round-tripped for SAML SPs depends on the version. If the SP entity has no properties collection, or the store doesn't map it, your `owner_team` value is silently dropped and is missing when the assertion is built.

## How to check

1. Save an SP with `Properties["owner_team"] = "finance"`.
2. Load it back through `ISamlServiceProviderStore.FindByEntityIdAsync(...)`.
3. Check whether the value is still there.

## If it is supported

Read the value in a custom claims or attribute service that runs while the assertion is built:

```csharp
public class OwnerTeamSamlClaimsService : DefaultSamlClaimsService // name may differ per version
{
    public override async Task<IEnumerable<Claim>> GetClaimsAsync(SamlClaimsContext ctx)
    {
        var claims = (await base.GetClaimsAsync(ctx)).ToList();
        if (ctx.ServiceProvider.Properties.TryGetValue("owner_team", out var team))
            claims.Add(new Claim("urn:contoso:owner_team", team));
        return claims;
    }
}
```

## If it is not supported (the safest assumption)

Keep the metadata in your own table, keyed by entity ID, and look it up in your customization:

```csharp
public class OwnerTeamLookup(AppDbContext db)
{
    public Task<string?> GetAsync(string entityId) =>
        db.SpMetadata.Where(x => x.EntityId == entityId)
          .Select(x => x.OwnerTeam).FirstOrDefaultAsync();
}
```

Another option is a custom `ISamlServiceProviderStore` that decorates the Duende store and enriches the SP with your extra data.

Also note that the begin-state `Program.cs` doesn't configure SAML at all yet. You first need `.AddSaml()`, an X.509 signing credential, and the SP store registration.
