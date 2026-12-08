# Dynamic providers with Spaces (IdentityServer 8.1)

I'm not certain of the exact 8.1 Spaces internals, so verify against the docs; here is the likely explanation.

## Why startup fails

Dynamic providers rely on IdentityServer's own `IOptionsMonitorCache<TOptions>` implementation for each provider's handler options type, so options are built lazily from the `IdentityProviderStore` per request. With Spaces, that cache must also be **space-aware** (keyed by space + scheme), so IdentityServer registers its own cache and validates the registration at startup. If you replace `IOptionsMonitorCache<YourOptions>` yourself, IdentityServer detects a conflicting/non-space-aware registration and fails fast instead of silently leaking provider config across spaces.

**Fix:** remove your custom `IOptionsMonitorCache` registration. Register the custom type only via the dynamic providers API:

```csharp
builder.Services.AddIdentityServer(o => { /* spaces enabled */ })
    .AddIdentityProviderStore<MyProviderStore>();

builder.Services.ConfigureOptions<MyCustomOptionsConfigurer>(); // or:
builder.Services.AddIdentityServer()
    .AddDynamicProvidersConfiguration? // depending on version
;
// typical pattern:
idsvr.Services.Configure<DynamicProviderOptions>(o =>
    o.AddProviderType<MyHandler, MyOptions, MyIdentityProvider>("myType"));
builder.Services.AddSingleton<IConfigureOptions<MyOptions>, MyConfigureOptions>();
```

Your `ConfigureAuthenticationOptions<MyOptions, MyIdentityProvider>` subclass configures options from the provider record; let IdentityServer own the cache.

## Behavior across spaces

- Provider definitions are resolved per space; a scheme `X` in space A is independent of `X` in space B.
- Options are cached per space+scheme, and invalidated per space.
- Callback paths are per scheme (`/federation/{scheme}/signin`), routed within the space's host/path.
- Static (code-registered) schemes are shared across all spaces; dynamic ones are not.
