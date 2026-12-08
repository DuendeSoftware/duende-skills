# Using an employee_id claim as the SAML NameID

By default, NameID is built from `sub`. To use `employee_id` instead, either configure the NameID source claim (if your version supports it) or implement a custom NameID generator.

## Option 1: configuration (if your version supports it)

```csharp
new SamlServiceProvider
{
    EntityId = "https://hr.contoso.com",
    // ...
    NameIdFormat = "urn:oasis:names:tc:SAML:1.1:nameid-format:unspecified",
    NameIdClaimType = "employee_id",
}
```

## Option 2: custom NameID generator

```csharp
public class EmployeeIdNameIdGenerator : ISamlNameIdGenerator
{
    public Task<SamlNameId> GenerateAsync(SamlNameIdContext context)
    {
        var employeeId = context.Subject.FindFirst("employee_id")?.Value;
        if (string.IsNullOrEmpty(employeeId))
            throw new InvalidOperationException("User has no employee_id; cannot issue NameID.");

        return Task.FromResult(new SamlNameId
        {
            Value = employeeId,
            Format = "urn:oasis:names:tc:SAML:1.1:nameid-format:unspecified"
        });
    }
}
```

Register it after `AddSaml()` so it replaces the default:

```csharp
builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)
    .AddSigningCredential(cert)
    .AddSaml()
    .AddInMemorySamlServiceProviders(Config.SamlServiceProviders);

builder.Services.Replace(ServiceDescriptor.Transient<ISamlNameIdGenerator, EmployeeIdNameIdGenerator>());
```

If only one SP should get `employee_id`, check `context.ServiceProvider.EntityId` and fall back to the default generator for the others.

## Make sure employee_id is in the principal

The claim must be available. Add it to the test user's claims, or emit it from your `IProfileService`:

```csharp
new TestUser { SubjectId = "1", Username = "alice", Claims = { new Claim("employee_id", "E12345") } }
```

## Considerations

- Use the `persistent` or `unspecified` format. Employee IDs are stable, but they are not opaque or pairwise.
- If the SP sends a `NameIDPolicy` with a different format, decide whether to honor it or return `InvalidNameIDPolicy`.
- NameIDs from SLO requests must still match, so keep the value stable.

(Interface names may vary by version. Look for the NameID service in the SAML namespace.)
