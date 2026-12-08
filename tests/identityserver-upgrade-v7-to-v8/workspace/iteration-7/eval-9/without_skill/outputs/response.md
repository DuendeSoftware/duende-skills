# IProfileService in v8

## Compile changes
In v8 with nullable annotations, `ProfileDataRequestContext.Client` and `IsActiveContext.Client` are nullable (`Client?`). v8 also targets newer .NET with stricter nullability, so warnings-as-errors builds fail on `context.Client.ClientId`.

## New runtime case
`IsActiveAsync` and `GetProfileDataAsync` can now be called **without a client**. Examples are server-side session validation and back-channel or session-management flows that run outside a client request. Here `context.Client` is `null`, and code that dereferences it throws `NullReferenceException`.

```csharp
public class ProfileService : IProfileService
{
    public Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var clientId = context.Client?.ClientId;
        if (clientId is null)
        {
            // no client context: return only standard requested claims
            context.AddRequestedClaims(context.Subject.Claims);
            return Task.CompletedTask;
        }
        if (clientId == "web") { /* client-specific claims */ }
        context.AddRequestedClaims(context.Subject.Claims);
        return Task.CompletedTask;
    }

    public Task IsActiveAsync(IsActiveContext context)
    {
        // default to active; apply client-specific rules only when a client exists
        context.IsActive = true;
        if (context.Client is { } client && client.ClientId == "blocked")
            context.IsActive = false;
        return Task.CompletedTask;
    }
}
```

Also check the v8 interface signatures. Methods may now take a `CancellationToken`, so implement the interface again from your IDE. Decide whether a missing client should mean "active" or "inactive" for your security model. Defaulting to inactive can sign users out unexpectedly.

The other v7 code in the file also needs the v8 changes: `IClock` becomes `TimeProvider`, `IClientStore` takes a `CancellationToken`, and the `ICache` changes apply.
