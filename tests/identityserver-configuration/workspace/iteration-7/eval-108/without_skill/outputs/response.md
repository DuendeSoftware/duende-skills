# Simplest way to get an `aud` claim: `EmitStaticAudienceClaim`

```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
    {
        options.EmitStaticAudienceClaim = true;
    })
    .AddInMemoryApiScopes(new[] { new ApiScope("api1") })
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

With this setting, every access token gets `aud = "{issuer}/resources"`, for example `https://identity.example.com/resources`. You don't need ApiResources.

In your API:
```csharp
builder.Services.AddAuthentication("Bearer")
    .AddJwtBearer(o =>
    {
        o.Authority = "https://identity.example.com";
        o.Audience = "https://identity.example.com/resources";
    });
```
Then enforce scopes with an authorization policy (`RequireClaim("scope", "api1")`).

Caveat: the audience is the same for all tokens. That's fine for one API. Once you have several APIs that need isolation, switch to `ApiResource`s, which give each API its own `aud` value.
