# Replacing `IClock` with `TimeProvider` in v8

v8 removes Duende's `IClock` abstraction. IdentityServer now uses .NET's built-in **`System.TimeProvider`**, and the property `UtcNow` is replaced by the method **`GetUtcNow()`**, which returns a `DateTimeOffset`.

## 1. Remove the custom clock

```csharp
// ❌ v7: remove both
builder.Services.AddSingleton<IClock, CustomClock>();
public class CustomClock : IClock { public DateTimeOffset UtcNow => DateTimeOffset.UtcNow; }
```

Your `CustomClock` just returned `DateTimeOffset.UtcNow`, which is exactly what `TimeProvider.System` does. IdentityServer registers `TimeProvider.System` by default, so in your case you can **delete the class and the registration**.

If you really need a custom clock (to shift time, for example), subclass `TimeProvider`:

```csharp
public class CustomTimeProvider : TimeProvider
{
    public override DateTimeOffset GetUtcNow() => DateTimeOffset.UtcNow; // custom logic here
}

builder.Services.AddSingleton<TimeProvider, CustomTimeProvider>();
```

## 2. Update the custom token validation code

```csharp
// ❌ v7
public class CustomTokenValidator : ICustomTokenRequestValidator
{
    private readonly IClock _clock;
    public CustomTokenValidator(IClock clock) => _clock = clock;

    public Task ValidateAsync(CustomTokenRequestValidationContext context)
    {
        var now = _clock.UtcNow.UtcDateTime;
        ...
    }
}

// ✅ v8
public class CustomTokenValidator : ICustomTokenRequestValidator
{
    private readonly TimeProvider _timeProvider;
    public CustomTokenValidator(TimeProvider timeProvider) => _timeProvider = timeProvider;

    public Task ValidateAsync(CustomTokenRequestValidationContext context, CancellationToken ct)
    {
        var now = _timeProvider.GetUtcNow().UtcDateTime;   // method, not property

        // e.g. lifetime check
        var token = context.Result!.ValidatedRequest;
        // if (expiresAt < now) { context.Result.IsError = true; ... }
        return Task.CompletedTask;
    }
}
```

The changes to make:
- Replace `IClock` with `TimeProvider` (constructor parameter and field).
- Replace `_clock.UtcNow` with `_timeProvider.GetUtcNow()`.
- Add `CancellationToken ct` to the async interface methods you implement. v8 adds it to all store and service interfaces, and removes `ICancellationTokenProvider`.

## 3. Tests get easier

Use `FakeTimeProvider` from `Microsoft.Extensions.TimeProvider.Testing` instead of a hand-written fake clock:

```csharp
var time = new FakeTimeProvider(new DateTimeOffset(2026, 1, 1, 0, 0, 0, TimeSpan.Zero));
var validator = new CustomTokenValidator(time);
time.Advance(TimeSpan.FromHours(1));
```

## Prerequisites

v8 requires `net10.0` and the latest stable 8.x `Duende.*` packages. The rest of the `Program.cs` shown also needs updating: `ICache<Client>` becomes a keyed `HybridCache` (`"ConfigurationStoreCache"`), and `IClientStore` needs a `CancellationToken` and the new `GetAllClientsAsync`.
