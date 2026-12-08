# Parameterized scopes (`transaction:abc123`)

## 1. Scope parser
Derive from `DefaultScopeParser` and override `ParseScopeValue`:

```csharp
using Duende.IdentityServer.Validation;
using Microsoft.Extensions.Logging;

public class ParameterizedScopeParser : DefaultScopeParser
{
    public ParameterizedScopeParser(ILogger<DefaultScopeParser> logger) : base(logger) { }

    public override void ParseScopeValue(ParseScopeContext scopeContext)
    {
        const string prefix = "transaction";
        const string separator = ":";

        if (scopeContext.RawValue.StartsWith(prefix + separator, StringComparison.Ordinal))
        {
            var parameter = scopeContext.RawValue.Substring(prefix.Length + separator.Length);
            if (string.IsNullOrWhiteSpace(parameter))
            {
                scopeContext.SetError("transaction id missing");
            }
            else
            {
                // ParsedName = "transaction" (must match the ApiScope name), ParsedParameter = "abc123"
                scopeContext.SetParsedValues(prefix, parameter);
            }
        }
        else if (scopeContext.RawValue == prefix)
        {
            scopeContext.SetError("transaction scope requires a parameter");
        }
        else
        {
            base.ParseScopeValue(scopeContext);
        }
    }
}
```

## 2. Registration (Program.cs)
```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(new IdentityResource[] { new IdentityResources.OpenId() })
    .AddInMemoryApiScopes(new[]
    {
        new ApiScope("transaction", "Transaction access")
    })
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "client",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret(builder.Configuration["Clients:Client:Secret"]!.Sha256()) },
            AllowedScopes = { "transaction" } // allowing the base name allows any parameter
        }
    })
    .AddScopeParser<ParameterizedScopeParser>()
    .AddProfileService<TransactionProfileService>();

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## 3. Reading the parameter in `IProfileService`
`context.RequestedResources` is a `ResourceValidationResult` with `ParsedScopes`:

```csharp
using System.Security.Claims;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public class TransactionProfileService : IProfileService
{
    public Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var transaction = context.RequestedResources?.ParsedScopes
            .FirstOrDefault(x => x.ParsedName == "transaction");

        if (transaction?.ParsedParameter is { } txId)
        {
            context.IssuedClaims.Add(new Claim("transaction_id", txId));
        }

        return Task.CompletedTask;
    }

    public Task IsActiveAsync(IsActiveContext context)
    {
        context.IsActive = true;
        return Task.CompletedTask;
    }
}
```

The access token's `scope` claim keeps the raw value `transaction:abc123`, and the new `transaction_id` claim holds `abc123`. Validate in your API (or in a custom validator) that the caller is actually allowed to use that transaction id.

Note: for client credentials tokens, the profile service is called for access tokens, but `context.Subject` represents the client, not a user.
