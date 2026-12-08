# Data Protection "no resolved space" in a background job

**Why:** with Spaces, Data Protection is partitioned per space: each space gets its own key ring or purpose. Normally the space comes from the HTTP request. A background job has no request, so nothing is resolved and the partitioned provider refuses to guess. That refusal is correct: guessing could encrypt one tenant's data with another tenant's keys.

**Fix:** set the space explicitly for the job's scope.

```csharp
public class TenantJob(IServiceScopeFactory scopes) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        using var scope = scopes.CreateScope();
        var spaces = scope.ServiceProvider.GetRequiredService<ISpaceManager>();
        var space = await spaces.FindByNameAsync("acme")
                    ?? throw new InvalidOperationException("Unknown space");

        using (scope.ServiceProvider.GetRequiredService<ISpaceContext>().Use(space)) // ambient space for this scope
        {
            var dp = scope.ServiceProvider.GetRequiredService<IDataProtectionProvider>()
                                          .CreateProtector("MyJob");
            // ... process this tenant's data
        }
    }
}
```

(Use whichever "set current space" API your version exposes: a space accessor, a scope helper, or an `IServiceScope` extension.) Use a new DI scope per tenant, and don't reuse services across spaces. For many tenants, loop over them, one scope each.

**Turning partitioning off?** Don't. A single shared key ring means data protected in one space (cookies, state, protected grants) can be unprotected in any other, which removes a core isolation boundary. Changing it on an existing deployment also invalidates everything protected so far (users get logged out, and some stored protected data may become unreadable). Only use an unpartitioned, explicitly named protector if the data really is global (not tenant-specific), and keep that separate and deliberate.
