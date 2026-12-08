# Mapping claims to custom SAML attribute names

Claims go through three stages:

```
AllowedScopes (identity resources) → RequestedClaimTypes (optional) → ClaimMappings → <saml:Attribute Name="...">
```

So you need to do two things:
1. Make sure `department` is a claim type of an **identity resource** that is in the SP's `AllowedScopes`. Otherwise it never reaches the mapping.
2. Add the `ClaimMappings` on the SP, or globally.

## 1. Identity resource for department

```csharp
public static IEnumerable<IdentityResource> IdentityResources =>
[
    new IdentityResources.OpenId(),
    new IdentityResources.Profile(),
    new IdentityResources.Email(),
    new IdentityResource("org", "Organization info", ["department"])
];
```

Your `IProfileService` must also issue the `department` claim. It's called with the requested claim types.

## 2. SP registration

```csharp
new SamlServiceProvider
{
    EntityId = "https://sp.example.com",
    DisplayName = "Example SP",
    AssertionConsumerServiceUrls =
    [
        new IndexedEndpoint { Location = "https://sp.example.com/acs", Binding = SamlBinding.HttpPost, Index = 0, IsDefault = true }
    ],
    AllowedScopes = ["openid", "email", "org"],
    RequestedClaimTypes = ["email", "department"],   // optional narrowing
    ClaimMappings = new Dictionary<string, string>
    {
        ["email"]      = "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress",
        ["department"] = "urn:custom:department"
    }
}
```

## Global defaults vs. per-SP

```csharp
.AddSaml(saml =>
{
    saml.DefaultClaimMappings = new Dictionary<string, string>
    {
        ["email"] = "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress",
        ["name"]  = "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/name",
    };
})
```

⚠️ A non-empty per-SP `ClaimMappings` **replaces** `DefaultClaimMappings` entirely. They are not merged. That's why the example above includes `email` again on the SP. Any default mapping you still want must be repeated in the per-SP dictionary.

Resulting assertion:

```xml
<saml:Attribute Name="http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress">
  <saml:AttributeValue>alice@example.com</saml:AttributeValue>
</saml:Attribute>
<saml:Attribute Name="urn:custom:department">
  <saml:AttributeValue>Finance</saml:AttributeValue>
</saml:Attribute>
```

If `department` doesn't appear, check that the `org` scope is in `AllowedScopes`, that the claim type is on the identity resource, and that the profile service emits it. For more dynamic per-SP logic, see `ISamlResourceResolver` or a custom `ISaml2SsoResponseGenerator`.
