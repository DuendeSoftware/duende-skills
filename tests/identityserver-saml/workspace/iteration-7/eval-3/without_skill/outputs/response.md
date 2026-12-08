# Mapping claims to custom SAML attribute names

Configure a claim → attribute-name mapping on the service provider. Only the claims you map and allow are released.

```csharp
new SamlServiceProvider
{
    EntityId = "https://app.example.com",
    AssertionConsumerServiceUrls = { new SamlEndpoint { Location = "https://app.example.com/saml/acs", Binding = SamlBindings.HttpPost } },

    // claim type -> SAML Attribute Name
    ClaimMappings = new Dictionary<string, string>
    {
        ["email"]      = "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress",
        ["department"] = "urn:custom:department",
    },
    AttributeNameFormat = "urn:oasis:names:tc:SAML:2.0:attrname-format:uri",
}
```

Make sure the claims are actually available:

- `email` comes from the `email` identity resource or your profile service.
- `department` is custom, so add it to the user and emit it from `IProfileService`:

```csharp
public class ProfileService : IProfileService
{
    public async Task GetProfileDataAsync(ProfileDataRequestContext ctx)
    {
        var user = await _users.FindAsync(ctx.Subject.GetSubjectId());
        ctx.IssuedClaims.Add(new Claim("email", user.Email));
        ctx.IssuedClaims.Add(new Claim("department", user.Department));
    }
    public Task IsActiveAsync(IsActiveContext ctx) { ctx.IsActive = true; return Task.CompletedTask; }
}
// builder.Services.AddIdentityServer()...AddProfileService<ProfileService>();
```

The resulting assertion:

```xml
<saml:Attribute Name="http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress"
                NameFormat="urn:oasis:names:tc:SAML:2.0:attrname-format:uri">
  <saml:AttributeValue>alice@contoso.com</saml:AttributeValue>
</saml:Attribute>
<saml:Attribute Name="urn:custom:department" NameFormat="urn:oasis:names:tc:SAML:2.0:attrname-format:uri">
  <saml:AttributeValue>Finance</saml:AttributeValue>
</saml:Attribute>
```

You may need more control, such as computed values, per-SP logic or multi-valued attributes. If so, replace or extend the SAML claims/attribute service and register it after `AddSaml()`. Property names (`ClaimMappings`, etc.) may vary by version, so check the SP model.
