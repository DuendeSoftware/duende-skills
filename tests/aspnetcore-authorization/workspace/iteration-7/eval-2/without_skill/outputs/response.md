# Scope-based policies for the products API

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Authority = builder.Configuration["Authentication:Authority"];
        options.Audience = builder.Configuration["Authentication:Audience"];
        options.MapInboundClaims = false; // keep "scope" as the claim type
    });

builder.Services.AddAuthorizationBuilder()
    .AddPolicy("catalog.read", policy => policy
        .RequireAuthenticatedUser()
        .RequireClaim("scope", "catalog.read"))
    .AddPolicy("catalog.write", policy => policy
        .RequireAuthenticatedUser()
        .RequireClaim("scope", "catalog.write"));

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/products", () => Results.Ok(new[]
{
    new { Id = 1, Name = "Widget", Price = 9.99 },
    new { Id = 2, Name = "Gadget", Price = 19.99 }
})).RequireAuthorization("catalog.read");

app.MapPost("/products", (object product) => Results.Created("/products/3", product))
   .RequireAuthorization("catalog.write");

app.MapDelete("/products/{id}", (int id) => Results.NoContent());

// ... remaining endpoints unchanged ...
app.MapGet("/health", () => Results.Ok("healthy"));

app.Run();
```

Notes:
- Duende IdentityServer emits `scope` as a JSON array, so each scope becomes a separate `scope` claim and `RequireClaim("scope", "catalog.read")` works. If your issuer emits a single space-delimited string (`"catalog.read catalog.write"`), use a custom requirement/handler that splits the value.
- `MapInboundClaims = false` prevents claim-type remapping to long URIs.
- Add `app.UseAuthorization()` — without it the policies are not evaluated. Missing token → 401; token without scope → 403.
