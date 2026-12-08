# Parameterized scopes: `transaction:abc123`

Three pieces: define the base scope `transaction`, a custom scope parser that splits name/parameter, and a profile service that reads `ParsedScopes`.

## 1. Scope parser

Subclass `DefaultScopeParser` and override `ParseScopeValue(ParseScopeContext)`.

```csharp
using Duende.IdentityServer.Validation;
using Microsoft.Extensions.Logging;

public class ParameterizedScopeParser : DefaultScopeParser
{
    public ParameterizedScopeParser(ILogger<DefaultScopeParser> logger) : base(logger) { }

    public override void ParseScopeValue(ParseScopeContext scopeContext)
    {
        const string transactionScopeName = "transaction";
        const string separator = ":";
        const string transactionScopePrefix = transactionScopeName + separator;

        var scopeValue = scopeContext.RawValue;

        if (scopeValue.StartsWith(transactionScopePrefix))
        {
            var parts = scopeValue.Split(separator, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length == 2)
            {
                // ParsedName = "transaction", ParsedParameter = "abc123"
                scopeContext.SetParsedValues(transactionScopeName, parts[1]);
            }
            else
            {
                scopeContext.SetError("transaction scope missing transaction parameter value");
            }
        }
        else if (scopeValue != transactionScopeName)
        {
            base.ParseScopeValue(scopeContext); // normal scopes
        }
        else
        {
            // bare "transaction" without parameter is not allowed
            scopeContext.SetIgnore();
        }
    }
}
```

## 2. Profile service

```csharp
using System.Security.Claims;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public class TransactionProfileService : IProfileService
{
    public Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var transaction = context.RequestedResources.ParsedScopes
            .FirstOrDefault(x => x.ParsedName == "transaction");

        if (transaction?.ParsedParameter is { Length: > 0 } transactionId)
        {
            // "abc123" for scope "transaction:abc123"
            context.IssuedClaims.Add(new Claim("transaction_id", transactionId));
        }

        // add other user claims as needed (e.g. context.AddRequestedClaims(...))
        return Task.CompletedTask;
    }

    public Task IsActiveAsync(IsActiveContext context)
    {
        context.IsActive = true;
        return Task.CompletedTask;
    }
}
```

## 3. Registration (Program.cs)

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(new IdentityResource[] { new IdentityResources.OpenId() })
    .AddInMemoryApiScopes(new[]
    {
        // Only the base name is registered; the parser maps "transaction:xyz" to it
        new ApiScope("transaction", "Authorize a specific transaction")
    })
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "payments-web",
            AllowedGrantTypes = GrantTypes.Code,
            ClientSecrets = { new Secret(builder.Configuration["Clients:PaymentsWeb:SecretHash"]) },
            RedirectUris = { "https://payments.example.com/signin-oidc" },
            AllowedScopes = { IdentityServerConstants.StandardScopes.OpenId, "transaction" }
        }
    })
    .AddScopeParser<ParameterizedScopeParser>()
    .AddProfileService<TransactionProfileService>();

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

The client requests `scope=openid transaction:abc123`. The access token's `scope` claim keeps the raw value (`transaction:abc123`) and also contains `transaction_id: abc123`. The API should still verify the user is allowed to act on that transaction — scopes authorize the client, not the user. Consider requiring consent so the user sees which transaction they approve.
