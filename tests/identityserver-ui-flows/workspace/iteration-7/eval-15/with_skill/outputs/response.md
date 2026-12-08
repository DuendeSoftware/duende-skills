# Dynamic providers + Spaces (IdentityServer 8.1)

## Why startup fails

With Spaces enabled, IdentityServer caches dynamic provider options **per space** through its own `IOptionsMonitorCache<TOptions>` implementation. If you replace `IOptionsMonitorCache<TOptions>` for your provider's options type, that per-space cache is gone, and IdentityServer detects this at startup and throws an `OptionsValidationException` when Spaces is configured.

A second likely cause: registering the custom type only via `DynamicProviders.AddProviderType(...)`. That doesn't wire up the per-space options plumbing.

### Fix

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.DynamicProviders.CacheIdleTimeout = TimeSpan.FromHours(1); // default
    })
    .AddIdentityProviderStore<MyIdentityProviderStore>()   // or AddConfigurationStore (EF)
    // register the custom type with AddDynamicProvider (not AddProviderType alone)
    .AddDynamicProvider<MyHandler, MyHandlerOptions, MyIdentityProvider>("my-type");

// configure options from the stored provider model
builder.Services.AddSingleton<IConfigureOptions<MyHandlerOptions>, MyConfigureOptions>();

// REMOVE your custom registration:
// builder.Services.AddSingleton<IOptionsMonitorCache<MyHandlerOptions>, MyCache>();  // ❌
```

If you needed the custom cache for invalidation, rely on IdentityServer's change tracking instead: store changes apply without restart.

## How dynamic providers behave across spaces

- Options and change tracking are cached **per space**. Two spaces can use the same scheme name (e.g. `"corp"`) with different authority/client settings; scheme names don't change.
- Changes in the store are picked up without restarting.
- `DynamicProviders.CacheIdleTimeout` (default 1 hour) evicts idle per-space entries.
- ASP.NET Core reuses an authentication handler already created for a scheme within the same request, so if you switch the current space later in that request, the handler keeps the first space's configuration. Resolve the space early (it's selected from origin/path) and don't change it mid-request.
- On the login page, discover providers via `IIdentityProviderStore` (dynamic) as well as `IAuthenticationSchemeProvider` (static); `GetSchemeAsync(name)` resolves dynamic ones in the current space.
- Licensing: dynamic providers require the Advanced or Custom edition (or legacy Enterprise); legacy customers need a compatible license key.
