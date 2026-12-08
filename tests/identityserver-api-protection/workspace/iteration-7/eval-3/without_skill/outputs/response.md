# Accepting both JWT and reference tokens

Register both handlers and forward to the right one per request: JWTs contain dots, reference tokens don't.

```bash
dotnet add package Microsoft.AspNetCore.Authentication.JwtBearer
dotnet add package Duende.AspNetCore.Authentication.OAuth2Introspection
```

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();
builder.Services.AddDistributedMemoryCache();

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "api1";
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };

        // Forward reference (opaque) tokens to introspection
        options.ForwardDefaultSelector = context =>
        {
            var auth = context.Request.Headers.Authorization.ToString();
            if (auth.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
            {
                var token = auth["Bearer ".Length..].Trim();
                if (!token.Contains('.'))
                    return "introspection";
            }
            return null;
        };
    })
    .AddOAuth2Introspection("introspection", options =>
    {
        options.Authority = "https://identity.example.com";
        options.ClientId = "api1";
        options.ClientSecret = builder.Configuration["Api:Secret"]; // api1_secret
        options.EnableCaching = true;
        options.CacheDuration = TimeSpan.FromMinutes(5);
    });

builder.Services.AddAuthorization(options =>
{
    options.FallbackPolicy = new Microsoft.AspNetCore.Authorization.AuthorizationPolicyBuilder()
        .RequireAuthenticatedUser()
        .RequireClaim("scope", "api1")
        .Build();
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

Alternatively, the Duende/IdentityModel helper `options.ForwardDefaultSelector = Selector.ForwardReferenceToken("introspection");` does the same check.

## IdentityServer side
`ApiResource("api1")` with `ApiSecrets = { new Secret("api1_secret".Sha256()) }` and scope `api1`. Clients needing reference tokens use `AccessTokenType.Reference`.
