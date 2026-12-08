# Why your ISamlLogoutNotificationService is ignored

## Why

`AddSaml()` registers its default services. Most of them use `TryAdd*`, which only registers a service if none is registered yet. That's why your other custom services, registered before `AddSaml()`, win.

`ISamlLogoutNotificationService` is evidently registered differently. Either:

- it's registered with `AddTransient`/`AddScoped` (not `TryAdd`), so the default is added after yours and becomes the last registration. DI resolves the last registration for a single service, so the default wins; or
- it's registered with `TryAddEnumerable`, or as a decorator or replacement, inside `AddSaml()`.

Either way, the default replaces yours.

## The fix

Register your implementation **after** `AddSaml()`, and preferably use `Replace` so only one registration remains:

```csharp
builder.Services.AddIdentityServer()
    .AddSaml()
    .AddInMemorySamlServiceProviders(...);

builder.Services.Replace(
    ServiceDescriptor.Transient<ISamlLogoutNotificationService, MyLogoutNotificationService>());
```

(`Replace` is in `Microsoft.Extensions.DependencyInjection.Extensions`.) Match the lifetime the default uses.

## How to confirm

Check what is registered:

```csharp
foreach (var d in builder.Services.Where(s => s.ServiceType == typeof(ISamlLogoutNotificationService)))
    Console.WriteLine(d.ImplementationType);
```

If you see two entries, the last one wins.

As a general rule, register customizations after `AddIdentityServer()` and `AddSaml()`. Then the order doesn't matter, whichever registration style the default uses.
