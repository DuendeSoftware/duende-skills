# Integration tests for a `duende-is-inmem` IdentityServer host

This tests IdentityServer's **real** endpoints (discovery and `/connect/token`). Nothing about authentication is mocked. The `Program.cs` and `WebApi.csproj` you included are an API project. The test project should reference the **IdentityServer host** you created with `dotnet new duende-is-inmem` (the template comes from the `Duende.Templates` NuGet package).

## 1. Test `.csproj` changes

**a) Switch to the Web SDK.** `WebApplicationFactory<T>` against a web host needs the ASP.NET Core shared framework.

```xml
<!-- ❌ Default test project SDK -->
<Project Sdk="Microsoft.NET.Sdk">

<!-- ✅ -->
<Project Sdk="Microsoft.NET.Sdk.Web">
```

**b) Add the packages and the project reference.**

```xml
<Project Sdk="Microsoft.NET.Sdk.Web">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <IsPackable>false</IsPackable>
  </PropertyGroup>

  <ItemGroup>
    <PackageReference Include="Microsoft.AspNetCore.Mvc.Testing" Version="10.0.0" /> <!-- WebApplicationFactory<T> -->
    <PackageReference Include="Duende.IdentityModel" Version="*" />                  <!-- discovery and token helpers -->
    <PackageReference Include="Microsoft.NET.Test.Sdk" Version="*" />
    <PackageReference Include="xunit" Version="*" />
    <PackageReference Include="xunit.runner.visualstudio" Version="*" />
  </ItemGroup>

  <ItemGroup>
    <ProjectReference Include="..\IdentityServerHost\IdentityServerHost.csproj" />
  </ItemGroup>
</Project>
```

## 2. Small changes to the host

Make `Program` visible to the test project. Add this at the end of the host's `Program.cs`:

```csharp
public partial class Program { }
```

Optionally, make the template's `Config` collections mutable, so tests can add or clear clients and scopes:

```csharp
// Config.cs: List<> instead of IEnumerable<>
public static List<Client> Clients = [ /* ... */ ];
public static List<ApiScope> ApiScopes = [ /* ... */ ];
public static List<IdentityResource> IdentityResources = [ /* ... */ ];
```

> **Caution:** xUnit runs test classes in parallel. Changing shared static `Config` lists from tests causes cross-test interference. Prefer separate collections per test, or a fresh factory per test, over changing shared statics.

The template already defines a client-credentials client (typically `m2m.client` with secret `secret` and scope `api1`). Check `Config.cs` and use those values.

## 3. Tests

```csharp
using Duende.IdentityModel.Client;
using Duende.IdentityServer.Services;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;

public class IdentityServerTests(WebApplicationFactory<Program> factory)
    : IClassFixture<WebApplicationFactory<Program>>
{
    // In-memory TestServer: no port, no certificate
    private readonly HttpClient _client = factory.CreateClient();

    [Fact]
    public async Task Discovery_document_is_available()
    {
        var disco = await _client.GetDiscoveryDocumentAsync();

        Assert.False(disco.IsError, disco.Error);
        Assert.NotNull(disco.TokenEndpoint);
        Assert.Contains("api1", disco.ScopesSupported);
    }

    [Fact]
    public async Task Can_request_client_credentials_token()
    {
        var token = await _client.RequestClientCredentialsTokenAsync(new()
        {
            Address = "connect/token",   // relative to the factory's BaseAddress
            ClientId = "m2m.client",
            ClientSecret = "secret",
            Scope = "api1"
        });

        Assert.False(token.IsError, token.Error);
        Assert.NotNull(token.AccessToken);
    }

    [Fact]
    public async Task Token_request_with_disco_endpoint()
    {
        var disco = await _client.GetDiscoveryDocumentAsync();
        var token = await _client.RequestClientCredentialsTokenAsync(new()
        {
            Address = disco.TokenEndpoint,
            ClientId = "m2m.client",
            ClientSecret = "secret",
            Scope = "api1"
        });

        Assert.False(token.IsError, token.Error);
    }

    [Fact]
    public async Task Wrong_secret_is_rejected()
    {
        var token = await _client.RequestClientCredentialsTokenAsync(new()
        {
            Address = "connect/token",
            ClientId = "m2m.client",
            ClientSecret = "nope",
            Scope = "api1"
        });

        Assert.True(token.IsError);
        Assert.Equal("invalid_client", token.Error);
    }

    [Fact]
    public void Can_resolve_in_process_services()
    {
        using var scope = factory.Services.CreateScope();
        Assert.NotNull(scope.ServiceProvider.GetRequiredService<IProfileService>());
    }
}
```

## Tips

- **CI:** derive custom factories from `WebApplicationFactory<Program>` and turn off automatic key management with `options.KeyManagement.Enabled = false` plus `.AddDeveloperSigningCredential(persistKey: false)`. Keys are then never written to disk. Never hard-code `localhost:5001`. Always go through `factory.CreateClient()`.
- **Token claims:** to check what's inside the token, use `new JsonWebTokenHandler().ReadJsonWebToken(token.AccessToken)` and assert on `client_id`, `scope` and `iss`.
