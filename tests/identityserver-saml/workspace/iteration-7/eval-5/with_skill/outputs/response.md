# Custom NameID from `employee_id`

Out of the box, `emailAddress` format uses the email claim and every other format uses `sub`. To use `employee_id`, implement `ISamlNameIdGenerator`.

## 1. Generator

```csharp
using Duende.IdentityServer.Saml;   // adjust namespaces to your version

public class EmployeeNameIdGenerator : ISamlNameIdGenerator
{
    public Task<NameIdGenerationResult> GenerateAsync(NameIdGenerationContext context, CancellationToken ct)
    {
        var employeeId = context.Subject.FindFirst("employee_id")?.Value;
        if (string.IsNullOrEmpty(employeeId))
        {
            return Task.FromResult(NameIdGenerationResult.Failure(
                StatusCodes.Responder,
                StatusCodes.UnknownPrincipal,
                "Employee ID claim not found."));
        }

        return Task.FromResult(NameIdGenerationResult.Success(
            new NameId(employeeId, context.ResolvedFormat)));
    }
}
```

If only some SPs should use the employee ID, branch on the SP or format in the context (for example `context.ServiceProvider.EntityId`) and fall back to `sub` or email otherwise.

## 2. Make sure `employee_id` is on the subject
`context.Subject` is the authenticated user's principal. Add `employee_id` at sign-in, as a session claim (for example `new IdentityServerUser(sub) { AdditionalClaims = { new Claim("employee_id", id) } }`), so it's available. With ASP.NET Identity, add it through your claims principal factory.

## 3. Register in Program.cs

```csharp
builder.Services.AddIdentityServer(options => options.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)
    .AddSaml(saml =>
    {
        saml.SupportedNameIdFormats =
        [
            SamlNameIdFormat.Unspecified,
            SamlNameIdFormat.EmailAddress,
            SamlNameIdFormat.Persistent    // advertise any format you issue
        ];
    })
    .AddInMemorySamlServiceProviders(Config.SamlServiceProviders);

// AddSaml() won't overwrite an existing registration, so before or after both work
builder.Services.AddTransient<ISamlNameIdGenerator, EmployeeNameIdGenerator>();
```

## 4. SP

```csharp
new SamlServiceProvider
{
    EntityId = "https://hr.example.com",
    DisplayName = "HR",
    AssertionConsumerServiceUrls = [ new IndexedEndpoint { Location = "https://hr.example.com/acs", Binding = SamlBinding.HttpPost, Index = 0, IsDefault = true } ],
    AllowedScopes = ["openid", "profile"],
    DefaultNameIdFormat = SamlNameIdFormat.Persistent   // or Unspecified
}
```

An employee ID is stable and not reassigned, so `persistent` (or `unspecified`) fits. Don't label it `emailAddress`. If the claim is missing, the SP gets a SAML `Responder/UnknownPrincipal` status instead of an assertion with a wrong NameID.
