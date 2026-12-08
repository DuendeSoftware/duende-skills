# Simplest way to get an `aud` claim: `EmitStaticAudienceClaim`

When you only use `ApiScope`s (no `ApiResource`s), IdentityServer adds **no** `aud` claim. For a single API, just turn on the static audience:

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    // Adds aud = "{issuer}/resources" to every access token
    options.EmitStaticAudienceClaim = true;
})
    .AddInMemoryApiScopes(new[] { new ApiScope("api1", "My API") })
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "client",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret(builder.Configuration["Clients:Client:SecretHash"]) },
            AllowedScopes = { "api1" }
        }
    });

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Token now contains e.g. `"aud": "https://identity.example.com/resources"`.

## API validation

```csharp
builder.Services.AddAuthentication("Bearer")
    .AddJwtBearer("Bearer", o =>
    {
        o.Authority = "https://identity.example.com";
        o.Audience = "https://identity.example.com/resources";
        o.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
    });
```

Then authorize on the `scope` claim (e.g. policy `RequireClaim("scope", "api1")`).

## Caveat

The static audience is the same for every token from this IdentityServer, so it doesn't distinguish APIs. If you later add a second API and need tokens for one not to be accepted by the other, switch to `ApiResource`s (the resource name becomes the `aud`). Note the value is derived from the issuer, so if `IssuerUri` changes, the audience changes too.
