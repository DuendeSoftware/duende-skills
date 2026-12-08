# Replacing IClock with TimeProvider in v8

v8 removes `Duende.IdentityServer.IClock` and uses .NET's built-in `System.TimeProvider` (available since .NET 8) instead.

## Changes
1. Delete `CustomClock` and its registration `AddSingleton<IClock, CustomClock>()`.
2. Inject `TimeProvider` wherever you used `IClock`:

```csharp
public class CustomTokenValidator : ICustomTokenRequestValidator
{
    private readonly TimeProvider _time;
    public CustomTokenValidator(TimeProvider time) => _time = time;

    public Task ValidateAsync(CustomTokenRequestValidationContext context)
    {
        var now = _time.GetUtcNow();   // was _clock.UtcNow
        // ...
        return Task.CompletedTask;
    }
}
```

3. IdentityServer registers `TimeProvider.System` by default. To override the time, for example in tests:

```csharp
builder.Services.AddSingleton<TimeProvider>(TimeProvider.System);
// tests: Microsoft.Extensions.TimeProvider.Testing
var fake = new FakeTimeProvider(DateTimeOffset.Parse("2026-01-01Z"));
services.AddSingleton<TimeProvider>(fake);
fake.Advance(TimeSpan.FromMinutes(5));
```

4. Replace `_clock.UtcNow.UtcDateTime` with `_time.GetUtcNow().UtcDateTime`.

If your custom clock had special behaviour, such as a time offset, subclass `TimeProvider` and override `GetUtcNow()`.
