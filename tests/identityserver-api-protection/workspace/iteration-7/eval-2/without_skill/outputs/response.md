# Validating reference tokens via introspection

Reference tokens are opaque handles; the API must call IdentityServer's introspection endpoint (`/connect/introspect`) authenticating as the API resource.

```bash
dotnet add package Duende.AspNetCore.Authentication.OAuth2Introspection
```

## IdentityServer side
```csharp
new ApiResource("invoicing")
{
    Scopes = { "invoicing" },
    ApiSecrets = { new Secret("invoicing_secret".Sha256()) }
};
```
The client must have `AccessTokenType = AccessTokenType.Reference`.

## API Program.cs
```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();
builder.Services.AddDistributedMemoryCache(); // for introspection result caching

builder.Services.AddAuthentication("introspection")
    .AddOAuth2Introspection("introspection", options =>
    {
        options.Authority = "https://auth.mycompany.com";
        options.ClientId = "invoicing";
        options.ClientSecret = builder.Configuration["Introspection:Secret"]; // "invoicing_secret" – keep out of source
        options.EnableCaching = true;
        options.CacheDuration = TimeSpan.FromMinutes(5);
        options.NameClaimType = "name";
        options.RoleClaimType = "role";
    });

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("invoicing", p => p.RequireAuthenticatedUser().RequireClaim("scope", "invoicing"));
    options.FallbackPolicy = options.GetPolicy("invoicing");
});

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers();
app.MapGet("/data", () => Results.Ok(new { message = "Protected data" }));
app.MapPost("/data", (DataModel model) => Results.Created($"/data/{model.Id}", model));
app.MapDelete("/data/{id}", (int id) => Results.NoContent());

app.Run();

public record DataModel(int Id, string Name, string Description);
```

## Notes
- ClientId/secret = API resource name and API secret (not a client).
- Introspection checks `active`, expiry, and revocation server-side; caching reduces load but delays revocation by the cache duration.
- Store the secret in user secrets / Key Vault, not appsettings committed to source control.
