# Validating reference tokens with introspection

Reference tokens are opaque handles, so the API can't validate them locally — it must call IdentityServer's introspection endpoint, authenticating as the API resource.

## 1. Package

```bash
dotnet add package Duende.AspNetCore.Authentication.OAuth2Introspection
```

## 2. Program.cs

```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.AddAuthentication("token")
    .AddOAuth2Introspection("token", options =>
    {
        options.Authority = "https://auth.mycompany.com";

        // ApiResource name + secret registered in IdentityServer
        options.ClientId = "invoicing";
        options.ClientSecret = builder.Configuration["Introspection:Secret"]; // "invoicing_secret"

        // Optional: cache introspection results to reduce load
        options.EnableCaching = true;
        options.CacheDuration = TimeSpan.FromMinutes(5);
    });

builder.Services.AddDistributedMemoryCache(); // needed when EnableCaching = true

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

Keep the secret out of source control (user secrets / Key Vault / env var).

## 3. IdentityServer side — ApiSecrets is required

```csharp
new ApiResource("invoicing")
{
    ApiSecrets = { new Secret("invoicing_secret".Sha256()) },
    Scopes = { "invoicing.read", "invoicing.write" }
};
```

Without `ApiSecrets`, the API cannot authenticate to the introspection endpoint and gets **401**. The client must also be configured with `AccessTokenType = AccessTokenType.Reference`.

## Troubleshooting

- **401 from introspection**: secret mismatch or missing `ApiSecrets`.
- **`active: false`**: token expired/revoked, or the token's scopes aren't associated with the `invoicing` resource (the API only sees tokens whose audience includes it).
- Caching trades instant revocation for performance — keep `CacheDuration` short.
- Note: in IdentityServer 8.0.11+, *clients* calling introspection without a secret are rejected with 401; API resources should always authenticate with a secret (or private_key_jwt).
