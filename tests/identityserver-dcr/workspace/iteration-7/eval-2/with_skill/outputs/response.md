# Securing `/connect/dcr` with JWT bearer + scope

Prerequisites: `Duende.IdentityServer.Configuration` and `Microsoft.AspNetCore.Authentication.JwtBearer` packages, `AddIdentityServerConfiguration()` registered.

## 1. Make the token audience valid

Add an API resource so access tokens for the `IdentityServer.Configuration` scope carry that audience:

```csharp
.AddInMemoryApiResources(new[]
{
    new ApiResource("IdentityServer.Configuration") { Scopes = { "IdentityServer.Configuration" } }
})
```

The existing `dcr.manager` client (client credentials, scope `IdentityServer.Configuration`) is the authorized caller.

## 2. Authentication + authorization policy

```csharp
builder.Services.AddIdentityServerConfiguration();

builder.Services.AddAuthentication()
    .AddJwtBearer("dcr", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "IdentityServer.Configuration";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("dcr", policy =>
    {
        policy.AddAuthenticationSchemes("dcr");
        policy.RequireAuthenticatedUser();
        policy.RequireClaim("scope", "IdentityServer.Configuration");
    });
});
```

## 3. Apply it to the endpoint

```csharp
var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();   // also runs authentication
app.UseAuthorization();

app.MapRazorPages();
app.MapDynamicClientRegistration()
    .RequireAuthorization("dcr");

app.Run();
```

Requests without a valid bearer token get 401; tokens without the `IdentityServer.Configuration` scope get 403.

## 4. Test

```bash
# get token
curl -X POST https://identity.example.com/connect/token \
  -d grant_type=client_credentials -d client_id=dcr.manager -d client_secret=dcr-secret \
  -d scope=IdentityServer.Configuration
# register
curl -X POST https://identity.example.com/connect/dcr -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"redirect_uris":["https://app.example.com/cb"],"grant_types":["authorization_code"]}'
```

Tips: never expose `/connect/dcr` anonymously; the authenticated principal is available as `context.Caller` in a custom `DynamicClientRegistrationValidator`, so you can make per-caller decisions; store the `dcr-secret` securely, not in code.
