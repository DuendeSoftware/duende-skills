# Why your `ISamlLogoutNotificationService` is ignored

Most SAML services are registered by `AddSaml()` with **TryAdd** semantics. It only adds defaults when nothing is registered yet, so registering your own implementation *before* `AddSaml()` works.

**`ISamlLogoutNotificationService` is the exception:** `AddSaml()` **replaces** that registration unconditionally. Your earlier registration gets overwritten with the default, so your code never runs.

## Fix: register it after `AddSaml()`

```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddSaml()
    .AddInMemorySamlServiceProviders(Config.SamlServiceProviders);

// Must come AFTER AddSaml()
builder.Services.Replace(
    ServiceDescriptor.Transient<ISamlLogoutNotificationService, SelectiveLogoutNotificationService>());
```

(`AddTransient` after `AddSaml()` also works, since the last registration wins for single-service resolution. `Replace` makes the intent explicit and avoids duplicates.)

## Check
- Resolve it at startup and confirm the type: `app.Services.GetRequiredService<ISamlLogoutNotificationService>().GetType()`.
- Use the same lifetime as the default (scoped/transient) if you depend on scoped services.

Also note that `AddIdentityServer()` already registers defaults for `ISamlSigningService`, `ISaml2IssuerNameService`, `ISaml2SloResponseGenerator` and the in-memory logout session store. Overrides for those should use `Replace` or come after `AddIdentityServer()`.
