# Automatic key management: 30-day rotation, 5-day propagation, 7-day retention

Duende IdentityServer turns on automatic key management by default. You set the timing through `options.KeyManagement`:

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.Enabled = true;
    options.KeyManagement.RotationInterval = TimeSpan.FromDays(30);    // new signing key every 30 days
    options.KeyManagement.PropagationTime = TimeSpan.FromDays(5);      // announced in discovery 5 days before use
    options.KeyManagement.RetentionDuration = TimeSpan.FromDays(7);    // kept in discovery 7 days after retirement
    options.KeyManagement.DeleteRetiredKeys = false;                   // keep retired keys in the store
})
    .AddInMemoryClients(/* ... unchanged ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryIdentityResources(/* ... */);
```

Notes:
- `PropagationTime` must be shorter than `RotationInterval`. Make it longer than the longest time any client or API caches discovery/JWKS.
- `RetentionDuration` should be longer than the longest token lifetime, so tokens signed with a retired key can still be validated.
- With `DeleteRetiredKeys = false`, expired keys stay in the key store, which is useful for auditing. They are no longer published after the retention period.
- By default, keys are stored on the file system (`~/keys` under the content root) and protected with ASP.NET Core Data Protection. In production, use a persistent shared store and a shared data protection configuration.
