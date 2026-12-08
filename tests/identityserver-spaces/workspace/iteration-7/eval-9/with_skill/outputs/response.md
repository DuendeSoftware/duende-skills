# Data Protection in background jobs: "no resolved space"

## Why it throws

With Spaces, `SpacesOptions.PartitionDataProtection` (default `true`) wraps the non-keyed `IDataProtectionProvider`. Every protector gets the purpose chain `space`, then the space ID, then your own purposes, which stops data protected in one space from being read in another.

A background job has no HTTP request, so `UseSpaceResolution()` never runs and there is no current space. Protect and unprotect calls therefore throw rather than guess a space.

## Fix: set the space explicitly

Use `ISpaceContextAccessor.SetSpace(...)` from `Duende.Spaces`:

```csharp
public sealed class TenantJob(
    IServiceScopeFactory scopes,
    ISpaceStore spaceStore) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        SpaceId spaceId = /* from your job definition or queue message, from a trusted source */;

        // SetSpace doesn't check that the space exists or is enabled, so check it here
        var space = await spaceStore.TryGetSpace(spaceId, ct);
        if (space is null) return;   // disabled or deleted

        await using var scope = scopes.CreateAsyncScope();
        var accessor = scope.ServiceProvider.GetRequiredService<ISpaceContextAccessor>();

        using (accessor.SetSpace(spaceId))
        {
            var dp = scope.ServiceProvider.GetRequiredService<IDataProtectionProvider>();
            var protector = dp.CreateProtector("MyJob.Payload");   // partitioned to this space
            var plain = protector.Unprotect(payload);
            // ... store or grant operations here also go to this space's pool
        }   // dispose scopes in reverse order
    }
}
```

Notes:

- Picking a space is a security decision. Take the space ID from trusted job metadata, not from user-controlled data.
- If the job runs for several spaces, use one `using` scope per space.
- For data that **every** space, or a non-Spaces app, must read, use the unpartitioned provider on purpose with `GetUnpartitioned()`. Don't use it as a way around this error. If you write a decorator around the provider, it must implement `IUnpartitionedDataProtectionSource` and forward `GetUnpartitioned()`.
- If you register your own `IDataProtectionProvider`, register it as a singleton **before** `AddSpaces`. A scoped registration throws.

## About turning off partitioning

```csharp
.AddSpaces(o => o.PartitionDataProtection = false); // don't do this in a deployed system
```

- Turning it off removes the separation between spaces: data protected in one space becomes readable in every other space.
- **After deployment it breaks things.** Everything protected while partitioning was on becomes unreadable. Users are signed out, persisted grants and other protected values become invalid, and users who rely on TOTP authenticators can't sign in. The only recovery is to turn partitioning back on.
- The Default space already retries a failed unprotect with the unpartitioned chain. That is a read-only fallback for data that existed before Spaces, and you don't need to turn partitioning off to get it.

So keep partitioning on and give the background job an explicit space.
