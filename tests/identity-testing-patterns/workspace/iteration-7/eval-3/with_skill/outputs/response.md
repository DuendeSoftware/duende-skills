# In-process IdentityServer for testing client credentials

The `Program.cs` you showed is an **API** (JWT Bearer only), not an IdentityServer host. To test token issuance, you need an IdentityServer host project, for example one created with `dotnet new duende-is-inmem` (from the `Duende.Templates` package), that exposes `public partial class Program { }`. The test project then hosts it with `WebApplicationFactory<Program>`, swaps in test clients and a static signing key, and calls `/connect/token` against the real IdentityServer endpoint.

## Test project

```xml
<Project Sdk="Microsoft.NET.Sdk.Web">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <IsPackable>false</IsPackable>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.AspNetCore.Mvc.Testing" Version="10.0.0" />
    <PackageReference Include="Duende.IdentityModel" Version="*" />
    <PackageReference Include="Microsoft.NET.Test.Sdk" Version="*" />
    <PackageReference Include="xunit" Version="*" />
    <PackageReference Include="xunit.runner.visualstudio" Version="*" />
  </ItemGroup>
  <ItemGroup>
    <ProjectReference Include="..\IdentityServerHost\IdentityServerHost.csproj" />
  </ItemGroup>
</Project>
```

## Test configuration

```csharp
using Duende.IdentityServer.Models;

public static class TestConfig
{
    public static IEnumerable<Client> Clients =>
    [
        new Client
        {
            ClientId = "test.service",
            ClientSecrets = [new Secret("test-secret".Sha256())],
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            AllowedScopes = { "api1" }   // only what the tests need
        }
    ];

    public static IEnumerable<ApiScope> ApiScopes =>
    [
        new ApiScope("api1", "Primary API"),
        new ApiScope("api2", "Not granted to test.service")
    ];

    public static IEnumerable<ApiResource> ApiResources =>
    [
        new ApiResource("my-api", "My API") { Scopes = { "api1" } }
    ];

    public static IEnumerable<IdentityResource> IdentityResources =>
    [
        new IdentityResources.OpenId()
    ];
}
```

## Factory

```csharp
using Duende.IdentityServer.Configuration;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

public sealed class IdentityServerFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");

        builder.ConfigureTestServices(services =>
        {
            services.AddIdentityServer(options =>
                {
                    options.Events.RaiseErrorEvents = true;
                    options.Events.RaiseFailureEvents = true;
                    // No automatic key management: nothing gets written to disk in CI
                    options.KeyManagement.Enabled = false;
                })
                .AddInMemoryClients(TestConfig.Clients)
                .AddInMemoryApiScopes(TestConfig.ApiScopes)
                .AddInMemoryApiResources(TestConfig.ApiResources)
                .AddInMemoryIdentityResources(TestConfig.IdentityResources)
                // Static, in-memory developer key. Tests only.
                .AddDeveloperSigningCredential(persistKey: false);
        });
    }
}
```

Stores added in `ConfigureTestServices` are registered after the host's own, so the in-memory test stores win. If your host also registers stores that clash, you can instead make its `Config` collections mutable, or skip its registration when the environment is `Testing`.

## Tests

```csharp
using System.Net;
using Duende.IdentityModel.Client;

public class TokenEndpointTests : IClassFixture<IdentityServerFactory>
{
    private readonly HttpClient _client;
    private readonly string _tokenEndpoint;

    public TokenEndpointTests(IdentityServerFactory factory)
    {
        _client = factory.CreateClient();
        // Use the test server's base address. Never hard-code localhost:5001.
        _tokenEndpoint = new Uri(_client.BaseAddress!, "connect/token").ToString();
    }

    [Fact]
    public async Task ClientCredentials_ShouldReturnAccessToken()
    {
        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = _tokenEndpoint,
            ClientId = "test.service",
            ClientSecret = "test-secret",
            Scope = "api1"
        });

        Assert.False(response.IsError, response.Error);
        Assert.False(string.IsNullOrEmpty(response.AccessToken));
        Assert.Equal("Bearer", response.TokenType);
        Assert.True(response.ExpiresIn > 0);
    }

    [Fact]
    public async Task ClientCredentials_ScopeNotAllowed_ReturnsInvalidScope()
    {
        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = _tokenEndpoint,
            ClientId = "test.service",
            ClientSecret = "test-secret",
            Scope = "api2"
        });

        Assert.True(response.IsError);
        Assert.Equal("invalid_scope", response.Error);
    }

    [Fact]
    public async Task ClientCredentials_WrongSecret_ReturnsInvalidClient()
    {
        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = _tokenEndpoint,
            ClientId = "test.service",
            ClientSecret = "wrong",
            Scope = "api1"
        });

        Assert.True(response.IsError);
        Assert.Equal("invalid_client", response.Error);
        Assert.Equal(HttpStatusCode.BadRequest, response.HttpStatusCode);
    }

    [Fact]
    public async Task Discovery_IsAvailable()
    {
        var disco = await _client.GetDiscoveryDocumentAsync();
        Assert.False(disco.IsError, disco.Error);
        Assert.EndsWith("/connect/token", disco.TokenEndpoint);
    }
}
```

## Testing the API against this server

To go end to end, point the API's `JwtBearerOptions.BackchannelHttpHandler` at `identityServerFactory.Server.CreateHandler()`, and set `Authority` to the in-process base address. The API then fetches the discovery document and JWKS in memory, with no network calls.
