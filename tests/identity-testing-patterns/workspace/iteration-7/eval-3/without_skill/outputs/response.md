# In-process IdentityServer with WebApplicationFactory: client credentials

The idea is a small IdentityServer host project, `IdentityServerHost`, with a `public partial class Program {}`. The test project starts it in memory with `WebApplicationFactory<Program>` and replaces its configuration with test clients.

## IdentityServer host (Program.cs)

```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();
app.UseIdentityServer();
app.Run();

public partial class Program { }
```

## Test configuration

```csharp
using Duende.IdentityServer.Models;

public static class TestConfig
{
    public const string ClientId = "test.client";
    public const string ClientSecret = "test-secret";

    public static IEnumerable<ApiScope> ApiScopes => new[] { new ApiScope("api1"), new ApiScope("api2") };

    public static IEnumerable<ApiResource> ApiResources => new[]
    {
        new ApiResource("my-api") { Scopes = { "api1" } }
    };

    public static IEnumerable<Client> Clients => new[]
    {
        new Client
        {
            ClientId = ClientId,
            ClientSecrets = { new Secret(ClientSecret.Sha256()) },
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            AllowedScopes = { "api1" },
            AccessTokenLifetime = 300
        }
    };
}
```

## Factory

```csharp
using Duende.IdentityServer;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

public class IdentityServerFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");

        builder.ConfigureTestServices(services =>
        {
            // Register the test resources and clients. In-memory stores registered later win.
            services.AddIdentityServer(options =>
                {
                    options.IssuerUri = "https://identity.test";
                    // Don't write signing keys to disk in tests
                    options.KeyManagement.Enabled = false;
                })
                .AddInMemoryApiScopes(TestConfig.ApiScopes)
                .AddInMemoryApiResources(TestConfig.ApiResources)
                .AddInMemoryClients(TestConfig.Clients)
                .AddDeveloperSigningCredential(persistKey: false);
        });
    }
}
```

> If the host already calls `AddIdentityServer`, calling it again in `ConfigureTestServices` adds the in-memory stores a second time. The last registration wins. A cleaner option is to let `Program.cs` read clients from a service or configuration you can override.

## Packages

```xml
<PackageReference Include="Microsoft.AspNetCore.Mvc.Testing" Version="10.0.0" />
<PackageReference Include="Duende.IdentityModel" Version="7.*" />
<PackageReference Include="xunit" Version="2.9.2" />
<PackageReference Include="xunit.runner.visualstudio" Version="2.8.2" />
<PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.12.0" />
<ProjectReference Include="..\IdentityServerHost\IdentityServerHost.csproj" />
```

## Tests

```csharp
using System.Net;
using System.Text.Json;
using Duende.IdentityModel.Client;

public class TokenEndpointTests : IClassFixture<IdentityServerFactory>
{
    private readonly HttpClient _client;
    public TokenEndpointTests(IdentityServerFactory factory) => _client = factory.CreateClient();

    [Fact]
    public async Task Client_credentials_returns_access_token()
    {
        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = "/connect/token",
            ClientId = TestConfig.ClientId,
            ClientSecret = TestConfig.ClientSecret,
            Scope = "api1"
        });

        Assert.False(response.IsError, response.Error);
        Assert.False(string.IsNullOrEmpty(response.AccessToken));
        Assert.Equal("Bearer", response.TokenType);
        Assert.Equal(300, response.ExpiresIn);
    }

    [Fact]
    public async Task Raw_form_post_works_too()
    {
        var res = await _client.PostAsync("/connect/token", new FormUrlEncodedContent(new Dictionary<string, string>
        {
            ["grant_type"] = "client_credentials",
            ["client_id"] = TestConfig.ClientId,
            ["client_secret"] = TestConfig.ClientSecret,
            ["scope"] = "api1"
        }));

        Assert.Equal(HttpStatusCode.OK, res.StatusCode);
        using var json = JsonDocument.Parse(await res.Content.ReadAsStringAsync());
        Assert.True(json.RootElement.TryGetProperty("access_token", out _));
    }

    [Fact]
    public async Task Wrong_secret_returns_invalid_client()
    {
        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = "/connect/token", ClientId = TestConfig.ClientId, ClientSecret = "nope", Scope = "api1"
        });
        Assert.True(response.IsError);
        Assert.Equal("invalid_client", response.Error);
    }

    [Fact]
    public async Task Disallowed_scope_returns_invalid_scope()
    {
        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = "/connect/token", ClientId = TestConfig.ClientId, ClientSecret = TestConfig.ClientSecret, Scope = "api2"
        });
        Assert.True(response.IsError);
        Assert.Equal("invalid_scope", response.Error);
    }

    [Fact]
    public async Task Discovery_document_is_served()
    {
        var disco = await _client.GetDiscoveryDocumentAsync();
        Assert.False(disco.IsError, disco.Error);
        Assert.EndsWith("/connect/token", disco.TokenEndpoint);
    }
}
```

## Notes

- `factory.CreateClient()` uses the in-memory TestServer, so no ports are opened and nothing conflicts in CI.
- Turn off automatic key management, or give it an in-memory store, so tests don't write key files. Without a license, Duende IdentityServer runs in development/trial mode, which is fine for tests.
- If an API under test must validate these tokens, point its JwtBearer `BackchannelHttpHandler` at `identityFactory.Server.CreateHandler()` and set `Authority` to the factory's base address (`http://localhost`).
