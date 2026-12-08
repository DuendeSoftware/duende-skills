# Integration tests for a `duende-is-inmem` IdentityServer host

The `duende-is-inmem` template creates an IdentityServer host. It has in-memory clients in `Config.cs`, test users, and Razor Pages for login. A typical client in that config is `m2m.client` with secret `511536EF-F270-4058-80CA-1C89C192F69A` and scope `scope1`. Check your `Config.cs` for the exact values.

## 1. Make `Program` visible to the test project

The template uses top-level statements, often through a `HostingExtensions` class. Add this line at the end of `Program.cs`:

```csharp
public partial class Program { }
```

The template's `Program.cs` wraps startup in `try/catch` with Serilog. That still works with `WebApplicationFactory`. Make sure the `catch` doesn't swallow the `HostAbortedException` that the factory uses. The template already filters it out (`when (ex is not HostAbortedException)`) in recent versions.

## 2. Test project .csproj

```xml
<Project Sdk="Microsoft.NET.Sdk">

  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <IsPackable>false</IsPackable>
    <IsTestProject>true</IsTestProject>
  </PropertyGroup>

  <ItemGroup>
    <PackageReference Include="Microsoft.AspNetCore.Mvc.Testing" Version="10.0.0" />
    <PackageReference Include="Duende.IdentityModel" Version="7.*" />
    <PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.12.0" />
    <PackageReference Include="xunit" Version="2.9.2" />
    <PackageReference Include="xunit.runner.visualstudio" Version="2.8.2" />
  </ItemGroup>

  <ItemGroup>
    <ProjectReference Include="..\IdentityServer\IdentityServer.csproj" />
  </ItemGroup>

</Project>
```

Key changes:
- `Microsoft.AspNetCore.Mvc.Testing` provides `WebApplicationFactory` and copies the host's `.deps.json` so the content root resolves (`wwwroot`, `appsettings.json`, Razor Pages).
- A `ProjectReference` to the IdentityServer host.
- The default `Microsoft.NET.Sdk` is fine here because Mvc.Testing brings in the ASP.NET framework reference. Some people use `Microsoft.NET.Sdk.Web` for test projects that host web apps; either works.

## 3. Factory

```csharp
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

public class IdentityServerFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Development"); // template's dev config (in-memory everything)

        builder.ConfigureTestServices(services =>
        {
            // Avoid writing key files under ./keys during test runs
            services.PostConfigure<Duende.IdentityServer.Configuration.IdentityServerOptions>(o =>
                o.KeyManagement.Enabled = false);
            services.AddIdentityServerBuilder().AddDeveloperSigningCredential(persistKey: false);
        });
    }
}
```

If `AddIdentityServerBuilder()` isn't available in your version, keep key management enabled. Tests still pass, but they write a `keys` folder. To avoid that, register an in-memory `ISigningKeyStore`.

## 4. Tests

```csharp
using System.Net;
using Duende.IdentityModel.Client;
using Microsoft.IdentityModel.JsonWebTokens;

public class IdentityServerEndpointTests(IdentityServerFactory factory) : IClassFixture<IdentityServerFactory>
{
    private readonly HttpClient _client = factory.CreateClient();

    [Fact]
    public async Task Discovery_document_is_valid()
    {
        var disco = await _client.GetDiscoveryDocumentAsync();

        Assert.False(disco.IsError, disco.Error);
        Assert.Equal("http://localhost", disco.Issuer);
        Assert.Equal("http://localhost/connect/token", disco.TokenEndpoint);
        Assert.Contains("client_credentials", disco.GrantTypesSupported);
        Assert.Contains("scope1", disco.ScopesSupported);
        Assert.NotEmpty(disco.KeySet!.Keys);
    }

    [Fact]
    public async Task Client_credentials_token_is_issued()
    {
        var disco = await _client.GetDiscoveryDocumentAsync();

        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = disco.TokenEndpoint,
            ClientId = "m2m.client",
            ClientSecret = "511536EF-F270-4058-80CA-1C89C192F69A",
            Scope = "scope1"
        });

        Assert.False(response.IsError, response.Error);
        Assert.Equal(HttpStatusCode.OK, response.HttpStatusCode);

        var jwt = new JsonWebTokenHandler().ReadJsonWebToken(response.AccessToken);
        Assert.Equal(disco.Issuer, jwt.Issuer);
        Assert.Equal("m2m.client", jwt.GetClaim("client_id").Value);
        Assert.Contains(jwt.Claims, c => c.Type == "scope" && c.Value == "scope1");
    }

    [Fact]
    public async Task Invalid_secret_is_rejected()
    {
        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = "/connect/token", ClientId = "m2m.client", ClientSecret = "wrong", Scope = "scope1"
        });

        Assert.True(response.IsError);
        Assert.Equal("invalid_client", response.Error);
    }
}
```

## Notes

- The issuer is `http://localhost`, from the TestServer, unless you set `IssuerUri`. Don't hard-code `https://localhost:5001`.
- These requests go through the real IdentityServer pipeline (endpoints, client validation, token creation), entirely in memory with no ports.
- Run `dotnet test` from the solution root after adding the test project with `dotnet sln add`.
