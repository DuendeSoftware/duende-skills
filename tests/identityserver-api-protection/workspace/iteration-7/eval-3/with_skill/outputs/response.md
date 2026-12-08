# Accepting both JWT and reference tokens

Use a JWT bearer handler as the default scheme and forward opaque (reference) tokens to an introspection handler with `Selector.ForwardReferenceToken`.

## Packages

```bash
dotnet add package Duende.AspNetCore.Authentication.JwtBearer
dotnet add package Duende.AspNetCore.Authentication.OAuth2Introspection
```

## Program.cs

```csharp
using Duende.AspNetCore.Authentication.JwtBearer;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "api1";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];

        // Tokens without a '.' are reference tokens -> introspection
        options.ForwardDefaultSelector = Selector.ForwardReferenceToken("introspection");
    })
    .AddOAuth2Introspection("introspection", options =>
    {
        options.Authority = "https://identity.example.com";
        options.ClientId = "api1";
        options.ClientSecret = builder.Configuration["Api:Secret"]; // "api1_secret"
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers().RequireAuthorization();

app.MapGet("/data", () => Results.Ok(new { message = "Protected data" })).RequireAuthorization();
app.MapPost("/data", (DataModel model) => Results.Created($"/data/{model.Id}", model)).RequireAuthorization();
app.MapDelete("/data/{id}", (int id) => Results.NoContent()).RequireAuthorization();

app.Run();

public record DataModel(int Id, string Name, string Description);
```

## How it works

- `ForwardReferenceToken` inspects the bearer token: **contains a dot** → JWT, validated locally (signature, issuer, `aud=api1`, `typ=at+jwt`); **no dot** → forwarded to the `"introspection"` scheme.
- The name passed to `ForwardReferenceToken(...)` must exactly match the `AddOAuth2Introspection` scheme name.
- Authorization policies see a uniform `ClaimsPrincipal` either way.

## IdentityServer configuration

```csharp
new ApiResource("api1")
{
    ApiSecrets = { new Secret("api1_secret".Sha256()) }, // required for introspection
    Scopes = { "api1.read", "api1.write" }
};
```

Clients receiving reference tokens set `AccessTokenType = AccessTokenType.Reference`. Keep `ValidTypes = ["at+jwt"]` to block JWT confusion attacks, and keep the secret out of source code.
