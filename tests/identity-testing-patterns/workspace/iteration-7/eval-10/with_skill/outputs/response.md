# The minimal in-process IdentityServer test

Host your IdentityServer project in the test process with **`WebApplicationFactory<Program>`**. Give it a static in-memory signing key (no automatic key management) and only the clients and scopes the tests need. Then call the real endpoints through `factory.CreateClient()`. There is no network, no port and no certificate.

## 1. Test project

```xml
<Project Sdk="Microsoft.NET.Sdk.Web">  <!-- Web SDK so the ASP.NET Core test APIs resolve -->
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <IsPackable>false</IsPackable>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.AspNetCore.Mvc.Testing" Version="*" />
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

The host must expose `public partial class Program { }`. The `duende-is-inmem` template from `Duende.Templates` is a good starting point.

## 2. Factory

```csharp
public sealed class IdentityServerFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.ConfigureTestServices(services =>
        {
            services.AddIdentityServer(o => o.KeyManagement.Enabled = false)
                .AddInMemoryClients(
                [
                    new Client
                    {
                        ClientId = "test.service",
                        ClientSecrets = [new Secret("test-secret".Sha256())],
                        AllowedGrantTypes = GrantTypes.ClientCredentials,
                        AllowedScopes = { "api1" }
                    }
                ])
                .AddInMemoryApiScopes([new ApiScope("api1")])
                .AddDeveloperSigningCredential(persistKey: false); // static, in memory, tests only
        });
    }
}
```

## 3. Test

```csharp
using Duende.IdentityModel.Client;

public class TokenTests(IdentityServerFactory factory) : IClassFixture<IdentityServerFactory>
{
    private readonly HttpClient _client = factory.CreateClient();

    [Fact]
    public async Task ClientCredentials_IssuesToken()
    {
        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = new Uri(_client.BaseAddress!, "connect/token").ToString(), // no hard-coded port
            ClientId = "test.service",
            ClientSecret = "test-secret",
            Scope = "api1"
        });

        Assert.False(response.IsError, response.Error);
        Assert.NotEmpty(response.AccessToken!);
    }
}
```

## Key points

- **Keys:** `KeyManagement.Enabled = false` plus `AddDeveloperSigningCredential(persistKey: false)` gives a predictable signing key, and nothing is written to disk in CI.
- **Ports:** `factory.CreateClient()` talks to the in-memory `TestServer`. Never use `localhost:5001`.
- **Minimal config:** register only the clients and scopes each test needs, so permission bugs aren't hidden by over-broad config.
- **Services:** use `factory.Services.CreateScope()` to reach real services such as `IProfileService`, stores or options.
- **Next steps:** parse the token with `JsonWebTokenHandler.ReadJsonWebToken` to check claims (`client_id`, `scope`, `iss`). To test an API against this IdP, point its JWT Bearer `BackchannelHttpHandler` at `factory.Server.CreateHandler()`.
