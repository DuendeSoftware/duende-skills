# Protecting the API with JWT bearer authentication

Add the package:

```bash
dotnet add package Microsoft.AspNetCore.Authentication.JwtBearer
```

## Program.cs

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(JwtBearerDefaults.AuthenticationScheme, options =>
    {
        options.Authority = builder.Configuration["IdentityServer:Authority"]; // https://identity.example.com
        options.Audience = "api1";
        options.RequireHttpsMetadata = true;
        options.MapInboundClaims = false; // keep "sub", "scope" etc. as-is

        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidateAudience = true,
            ValidateLifetime = true,
            ValidateIssuerSigningKey = true,
            // Only accept access tokens (IdentityServer sets typ = at+jwt)
            ValidTypes = new[] { "at+jwt" },
            ClockSkew = TimeSpan.FromMinutes(1),
            NameClaimType = "name",
            RoleClaimType = "role"
        };
    });

builder.Services.AddAuthorization(options =>
{
    // Secure by default: every endpoint requires an authenticated user
    options.FallbackPolicy = new Microsoft.AspNetCore.Authorization.AuthorizationPolicyBuilder()
        .RequireAuthenticatedUser()
        .Build();

    options.AddPolicy("read", p => p.RequireAuthenticatedUser().RequireClaim("scope", "api1"));
});

var app = builder.Build();

app.UseHttpsRedirection();
app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers().RequireAuthorization();

app.MapGet("/data", () => Results.Ok(new { message = "Protected data" }))
   .RequireAuthorization("read");
app.MapPost("/data", (DataModel model) => Results.Created($"/data/{model.Id}", model))
   .RequireAuthorization("read");
app.MapDelete("/data/{id}", (int id) => Results.NoContent())
   .RequireAuthorization("read");

app.Run();

public record DataModel(int Id, string Name, string Description);
```

## Notes
- `Authority` lets the handler download discovery + JWKS and rotate keys automatically.
- `Audience = "api1"` requires the `aud` claim to contain the API resource name (configure `ApiResource("api1")` with scopes in IdentityServer).
- `ValidTypes = at+jwt` prevents identity tokens being used as access tokens (token-type confusion).
- Keep `RequireHttpsMetadata = true` outside development.
- `UseAuthentication` must come before `UseAuthorization`.
- Use a fallback policy so new endpoints aren't accidentally public; use `.AllowAnonymous()` for intentionally public ones.
