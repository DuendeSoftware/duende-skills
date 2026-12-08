# Flaky IdentityServer integration tests in CI: common pitfalls and fixes

## 1. Automatic key management writes to disk

By default, Duende IdentityServer creates signing keys and stores them in a `keys` folder under the content root, protected with ASP.NET Data Protection. In CI this can fail in several ways: the folder may be read-only, parallel test runs can race on the same files, a different Data Protection key ring can't decrypt the stored keys, or old keys are left behind from earlier runs.

**Fix:** turn off key management in tests and use a static or in-memory signing key:

```csharp
builder.ConfigureTestServices(services =>
{
    services.AddIdentityServer(o => o.KeyManagement.Enabled = false)
        .AddDeveloperSigningCredential(persistKey: false);   // in-memory key, nothing on disk
    // or: .AddSigningCredential(new RsaSecurityKey(RSA.Create(2048)) { KeyId = "test" }, "RS256");
});
```

If you want to keep key management enabled, give it an in-memory store so nothing is written to disk:

```csharp
services.AddSingleton<ISigningKeyStore, InMemorySigningKeyStore>(); // your own simple implementation
```

Also use `services.AddDataProtection().UseEphemeralDataProtectionProvider();` in tests, so Data Protection keys aren't saved either.

## 2. Port conflicts on localhost:5001

The cause is starting the real host with `app.Run()`/Kestrel, or using `launchSettings.json`/`ASPNETCORE_URLS`, in tests. Parallel test projects or CI agents then fight over port 5001.

**Fix:** use `WebApplicationFactory<Program>`. It runs on the in-memory `TestServer`, so no socket is opened:

```csharp
var client = factory.CreateClient(); // BaseAddress = http://localhost, no real port
```

If you really need Kestrel, for example for browser tests, bind to port 0 (`UseUrls("http://127.0.0.1:0")`) and read the assigned address from `IServerAddressesFeature`.

## 3. The API calls the real authority (`https://localhost:5001`)

Your API's `appsettings.json` sets `Authentication:Authority = https://localhost:5001`. During tests, JwtBearer tries to fetch `/.well-known/openid-configuration` from there and fails, or hangs waiting for a timeout.

**Fix options:**
- Replace authentication with a test handler (`AddScheme<..., TestAuthHandler>("Test")` as the default scheme), or
- Route the backchannel to the in-process IdentityServer:

```csharp
apiBuilder.ConfigureTestServices(s =>
    s.PostConfigure<JwtBearerOptions>("Bearer", o =>
    {
        o.Authority = identityFactory.Server.BaseAddress.ToString().TrimEnd('/'); // http://localhost
        o.RequireHttpsMetadata = false;
        o.BackchannelHttpHandler = identityFactory.Server.CreateHandler();
    }));
```

- Or set `o.Configuration` to a fixed `OpenIdConnectConfiguration` containing a static test signing key.

## 4. Issuer mismatch

In tests the issuer comes from the TestServer (`http://localhost`), not from `https://localhost:5001`. Hard-coded `ValidIssuer` values then fail. Set `options.IssuerUri` explicitly in the test IdentityServer, or read the issuer from discovery.

## 5. HTTPS redirection and HSTS

`UseHttpsRedirection()` turns TestServer requests into 307 redirects, and in CI there is no dev certificate. Run the tests in a `Testing` environment that skips HTTPS redirection, or create clients with `new WebApplicationFactoryClientOptions { BaseAddress = new Uri("https://localhost") }`.

## 6. Shared state and parallelism

- Static fields such as "current user" or keys created per test leak across xUnit test classes that run in parallel. Keep principals per request, for example in headers.
- Share one factory per fixture with `IClassFixture` or `ICollectionFixture`, and don't create a factory in every test.
- EF Core stores: use a unique SQLite in-memory connection or database name per factory, not a shared file DB.

## 7. Environment and config drift

- Use `builder.UseEnvironment("Testing")` and `UseSetting(...)`/`ConfigureAppConfiguration` so tests don't depend on `appsettings.Development.json` or on CI environment variables.
- Make sure `public partial class Program {}` exists, and that the test project references the host project.

## 8. Licensing and time

- Without a license key, IdentityServer logs warnings but still works for tests. Don't fail tests on warning logs.
- Avoid assertions that depend on the clock, such as exact `exp` values. Allow some tolerance, or inject a fake `TimeProvider`.

## Checklist

| Symptom | Fix |
|---|---|
| `keys/` folder writes or failures | `KeyManagement.Enabled = false` + `AddDeveloperSigningCredential(false)` or in-memory key |
| Address already in use :5001 | `WebApplicationFactory` / TestServer, or port 0 |
| IDX20803 "unable to obtain configuration" | backchannel handler to TestServer, or a test auth scheme |
| IDX10205 issuer invalid | explicit `IssuerUri` / issuer from discovery |
| 307 responses | skip HTTPS redirection in the Testing environment |
