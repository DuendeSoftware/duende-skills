# Scope-based authorization

IdentityServer normally emits `scope` as a JSON array, which becomes multiple `scope` claims. If it emits a single space-delimited string (`"api1.read api1.write"`, e.g. `EmitScopesAsSpaceDelimitedStringInJwt = true`, or introspection results), `RequireClaim("scope", "api1.read")` fails because the claim value is the whole string. Split it into separate claims.

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.JwtBearer;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "api1";
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
    });

builder.Services.AddTransient<IClaimsTransformation, ScopeClaimsTransformation>();

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("read", p => p.RequireAuthenticatedUser().RequireClaim("scope", "api1.read"));
    options.AddPolicy("write", p => p.RequireAuthenticatedUser().RequireClaim("scope", "api1.write"));
});

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers();

app.MapGet("/data", () => Results.Ok(new { message = "Data" })).RequireAuthorization("read");
app.MapPost("/data", (DataModel model) => Results.Created($"/data/{model.Id}", model)).RequireAuthorization("write");
app.MapDelete("/data/{id}", (int id) => Results.NoContent()).RequireAuthorization("write");

app.Run();

public record DataModel(int Id, string Name, string Description);

public class ScopeClaimsTransformation : IClaimsTransformation
{
    public Task<ClaimsPrincipal> TransformAsync(ClaimsPrincipal principal)
    {
        if (principal.Identity is not ClaimsIdentity identity) return Task.FromResult(principal);

        var scopeClaims = identity.FindAll("scope").Where(c => c.Value.Contains(' ')).ToList();
        foreach (var claim in scopeClaims)
        {
            identity.RemoveClaim(claim);
            foreach (var s in claim.Value.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            {
                if (!identity.HasClaim("scope", s))
                    identity.AddClaim(new Claim("scope", s, claim.ValueType, claim.Issuer));
            }
        }
        return Task.FromResult(principal);
    }
}
```

Notes:
- Claims transformation can run more than once per request; the code is idempotent.
- Duende's `Duende.IdentityModel.AspNetCore` / older `IdentityModel.AspNetCore.AccessTokenValidation` also provides `ScopeClaimsTransformation`/`RequireScope` helpers if you prefer a package.
- `MapInboundClaims = false` keeps the claim type as `scope`.
- DELETE is protected with the write scope; adjust as needed.
