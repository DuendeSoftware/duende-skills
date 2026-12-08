# Securing the API with JWT Bearer authentication

## 1. Add the package

```bash
dotnet add package Microsoft.AspNetCore.Authentication.JwtBearer
```

## 2. Program.cs

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(JwtBearerDefaults.AuthenticationScheme, options =>
    {
        // From appsettings.json: "https://identity.example.com"
        options.Authority = builder.Configuration["IdentityServer:Authority"];

        // Must match the ApiResource name in IdentityServer
        options.Audience = "api1";

        // Prevent JWT confusion attacks: only accept access tokens (RFC 9068)
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];

        // Default is true; keep HTTPS metadata in production
        options.RequireHttpsMetadata = true;
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers().RequireAuthorization();

app.MapGet("/data", () => Results.Ok(new { message = "Protected data" }))
    .RequireAuthorization();
app.MapPost("/data", (DataModel model) => Results.Created($"/data/{model.Id}", model))
    .RequireAuthorization();
app.MapDelete("/data/{id}", (int id) => Results.NoContent())
    .RequireAuthorization();

app.Run();

public record DataModel(int Id, string Name, string Description);
```

## 3. WebApi.csproj

```xml
<Project Sdk="Microsoft.NET.Sdk.Web">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.AspNetCore.Authentication.JwtBearer" Version="10.0.*" />
  </ItemGroup>
</Project>
```

## Why these settings matter

- **Authority**: the handler downloads discovery + JWKS from `https://identity.example.com/.well-known/openid-configuration` and validates signature and issuer.
- **Audience = `api1`**: validates the `aud` claim. IdentityServer sets `aud` from the `ApiResource` name, so on the IdentityServer side you need:
  ```csharp
  new ApiResource("api1") { Scopes = { "api1.read", "api1.write" } }
  ```
  Without `Audience`, audience validation is effectively skipped — don't do that.
- **`ValidTypes = ["at+jwt"]`**: IdentityServer stamps `typ: at+jwt` on access tokens. Without this check, an attacker could replay an *identity token* (same issuer, same signing key) as an access token.
- **Middleware order**: `UseAuthentication()` then `UseAuthorization()`, after `UseRouting()`.

Next steps: add scope-based policies (e.g. `api1.read` for GET, `api1.write` for POST/DELETE) with `policy.RequireClaim("scope", "api1.read")`.
