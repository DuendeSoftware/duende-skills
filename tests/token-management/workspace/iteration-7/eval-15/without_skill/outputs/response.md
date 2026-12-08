# UseCacheAutoTuning

I'm not fully certain of this exact option name in v4.0.0; to my knowledge it relates to the client-credentials token cache. Behavior as I understand it:

- **Default: `true`** (enabled).
- What it does: instead of using a fixed cache duration, the cache lifetime is automatically derived from the token response's `expires_in`, minus the `CacheLifetimeBuffer` (default 60 s). So a token valid for 3600 s is cached ~3540 s. When disabled, a fixed default cache lifetime is used (configurable, e.g. `DefaultCacheLifetime`) regardless of `expires_in`, which is useful when the AS returns odd/missing `expires_in` values.

```csharp
builder.Services.AddClientCredentialsTokenManagement(o =>
{
    o.UseCacheAutoTuning = true;     // default
    o.CacheLifetimeBuffer = 60;
});
```

Verify against the v4 docs/XML docs for your installed version.
