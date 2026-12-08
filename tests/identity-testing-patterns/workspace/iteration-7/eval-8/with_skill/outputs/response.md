# Fixing IdentityServer integration tests that fail in CI

The two symptoms have two separate causes:

- **Key files written to disk:** automatic key management is still on in the tests.
- **Port conflicts on `localhost:5001`:** the tests use real Kestrel URLs instead of the in-memory `TestServer`.

Below are the fixes, followed by other common pitfalls.

## 1. Turn off automatic key management and use a static, in-memory key

```csharp
// ❌ Automatic key management creates and rotates keys and writes them to ./keys on disk.
//    In CI that can't be written, gets shared between parallel test runs, or is slow.
services.AddIdentityServer();

// ✅ In the test factory
builder.ConfigureTestServices(services =>
{
    services.AddIdentityServer(options =>
        {
            options.KeyManagement.Enabled = false;
        })
        .AddInMemoryClients(TestConfig.Clients)
        .AddInMemoryApiScopes(TestConfig.ApiScopes)
        .AddDeveloperSigningCredential(persistKey: false); // in memory only, never written to disk
});
```

Use `persistKey: false`. The default (`true`) writes `tempkey.jwk` to disk, which causes the same problem. Never use a developer signing credential in production.

## 2. Don't hard-code ports. Use the `TestServer` from `WebApplicationFactory`

```csharp
// ❌ Needs a real listener on port 5001: clashes with other jobs and parallel runs
var response = await http.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
{
    Address = "https://localhost:5001/connect/token", ...
});

// ✅ In-memory TestServer: no socket and no port
public class TokenTests(IdentityServerFactory factory) : IClassFixture<IdentityServerFactory>
{
    private readonly HttpClient _client = factory.CreateClient();

    [Fact]
    public async Task ClientCredentials_Works()
    {
        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = new Uri(_client.BaseAddress!, "connect/token").ToString(),
            ClientId = "test.service",
            ClientSecret = "test-secret",
            Scope = "api1"
        });
        Assert.False(response.IsError, response.Error);
    }
}
```

## 3. API under test: don't point `Authority` at `https://localhost:5001`

Your `Program.cs` reads `Authentication:Authority` from `appsettings.json` (`https://localhost:5001`). In tests, the JWT Bearer handler would try to download discovery and JWKS from that address and fail. Do one of these:

- **Option A:** replace authentication with a `TestAuthHandler` that supplies the `ClaimsPrincipal` per test (best for testing policies).
- **Option B:** validate self-signed test tokens with a static `IssuerSigningKey` and no `Authority` (`PostConfigure<JwtBearerOptions>("Bearer", ...)`).
- **Option C (end to end):** route the API's backchannel to the in-process IdentityServer:

```csharp
apiBuilder.ConfigureTestServices(services =>
    services.PostConfigure<JwtBearerOptions>("Bearer", o =>
    {
        o.Authority = idpFactory.Server.BaseAddress.ToString().TrimEnd('/'); // http://localhost
        o.RequireHttpsMetadata = false;
        o.BackchannelHttpHandler = idpFactory.Server.CreateHandler(); // in memory
    }));
```

Never disable authorization to make tests pass. That hides 401 and 403 bugs.

## 4. Other pitfalls

| Pitfall | Fix |
|---|---|
| Configuration and environment leak in (dev certificates, `appsettings.Development.json`, real databases) | `builder.UseEnvironment("Testing")` and override settings in `ConfigureAppConfiguration` / `ConfigureTestServices` |
| Shared mutable static `Config` lists, or a shared `TestClaimsProvider`, while xUnit runs tests in parallel | Use separate collections per test, or a fresh factory per class; reset state in `IAsyncLifetime.InitializeAsync`; use `[Collection]` to make shared fixtures run one at a time |
| Over-broad test clients that hide scope bugs | Register only the clients and scopes each test needs |
| No `openid` scope on interactive (code flow) clients | Add `IdentityServerConstants.StandardScopes.OpenId` |
| Self-signed token audience doesn't match `my-api` | The token's `aud` must equal `ValidAudience` |
| Aspire tests request tokens before the IdP is up | `await app.ResourceNotifications.WaitForResourceHealthyAsync("idp", ct)` |
| HTTPS redirection or HSTS in the test pipeline | `TestServer` handles `https://localhost` base addresses, so set `ClientOptions.BaseAddress` if needed rather than binding ports |

## 5. A CI-safe factory

```csharp
public sealed class IdentityServerFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.ConfigureTestServices(services =>
        {
            services.AddIdentityServer(o =>
                {
                    o.KeyManagement.Enabled = false;
                    o.Events.RaiseErrorEvents = true;
                    o.Events.RaiseFailureEvents = true;
                })
                .AddInMemoryClients(TestConfig.Clients)
                .AddInMemoryApiScopes(TestConfig.ApiScopes)
                .AddInMemoryApiResources(TestConfig.ApiResources)
                .AddInMemoryIdentityResources(TestConfig.IdentityResources)
                .AddDeveloperSigningCredential(persistKey: false);
        });
    }
}
```

With this factory, nothing is written to disk, no port is opened, and every test runs against the same predictable signing key.
