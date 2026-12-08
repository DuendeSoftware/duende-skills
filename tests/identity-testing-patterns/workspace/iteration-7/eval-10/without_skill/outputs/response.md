# Minimal in-process IdentityServer for integration tests

The smallest working setup uses `WebApplicationFactory<Program>` on your IdentityServer host, with test clients, no key files and no real ports.

```csharp
// Host: IdentityServer/Program.cs
var builder = WebApplication.CreateBuilder(args);
builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);
var app = builder.Build();
app.UseIdentityServer();
app.Run();

public partial class Program { }   // lets the test project see Program
```

```csharp
// Tests
using Duende.IdentityModel.Client;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;

public class IdsFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(Microsoft.AspNetCore.Hosting.IWebHostBuilder builder) =>
        builder.ConfigureTestServices(services =>
            services.AddIdentityServer(o => o.KeyManagement.Enabled = false)
                .AddDeveloperSigningCredential(persistKey: false)
                .AddInMemoryApiScopes([new ApiScope("api1")])
                .AddInMemoryClients([new Client
                {
                    ClientId = "test",
                    ClientSecrets = { new Secret("secret".Sha256()) },
                    AllowedGrantTypes = GrantTypes.ClientCredentials,
                    AllowedScopes = { "api1" }
                }]));
}

public class TokenTests(IdsFactory factory) : IClassFixture<IdsFactory>
{
    [Fact]
    public async Task Issues_token()
    {
        var client = factory.CreateClient();   // in-memory TestServer, http://localhost

        var token = await client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = "/connect/token", ClientId = "test", ClientSecret = "secret", Scope = "api1"
        });

        Assert.False(token.IsError, token.Error);
        Assert.NotNull(token.AccessToken);
    }
}
```

Test packages: `Microsoft.AspNetCore.Mvc.Testing`, `Duende.IdentityModel`, xUnit, plus a `ProjectReference` to the host.

## The key points

1. `WebApplicationFactory<Program>`: runs in memory, so no ports are opened.
2. In-memory clients, resources and scopes, overridden in `ConfigureTestServices`.
3. `KeyManagement.Enabled = false` + an in-memory signing key, so nothing is written to disk.
4. Use `factory.CreateClient()` for token and discovery calls. If an API under test has to validate the tokens, give it `factory.Server.CreateHandler()` as the JwtBearer `BackchannelHttpHandler` and `http://localhost` as the authority.

If you don't have a separate host project, you can build the server inline with `WebApplication.CreateBuilder()` + `builder.WebHost.UseTestServer()` + `app.StartAsync()`, then call `app.GetTestClient()`.
