# Don't parse access tokens in the client

An access token is meant **for the API (the audience)**. To the client it is **opaque**. Its format is something the server and API agree on, and it can change from JWT to reference token or encrypted token at any time, which is exactly what happened to you. Clients should never read claims from it.

## The correct sources of user info
1. **The ID token.** It is meant for the client, and it's where the client learns who the user is. The OIDC handler validates it and turns its claims into `User.Claims`.
2. **The UserInfo endpoint.** Call it with the access token to get profile claims such as `name` and `email`.

## ASP.NET Core client (OIDC handler)
```csharp
builder.Services.AddAuthentication(o =>
{
    o.DefaultScheme = "cookie";
    o.DefaultChallengeScheme = "oidc";
})
.AddCookie("cookie")
.AddOpenIdConnect("oidc", o =>
{
    o.Authority = builder.Configuration["IdentityServer:Authority"];
    o.ClientId = "web.app";
    o.ClientSecret = "secret";
    o.ResponseType = "code";
    o.Scope.Clear();
    o.Scope.Add("openid");
    o.Scope.Add("profile");   // name
    o.Scope.Add("email");     // email
    o.GetClaimsFromUserInfoEndpoint = true;
    o.MapInboundClaims = false;
    o.TokenValidationParameters.NameClaimType = "name";
    o.ClaimActions.MapUniqueJsonKey("email", "email");
    o.SaveTokens = true;
});
builder.Services.AddAuthorization();

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/me", (HttpContext ctx) => new
{
    Name = ctx.User.FindFirst("name")?.Value,
    Email = ctx.User.FindFirst("email")?.Value
}).RequireAuthorization();
app.Run();
```

## Manual UserInfo call (IdentityModel)
```csharp
var client = httpClientFactory.CreateClient();
var disco = await client.GetDiscoveryDocumentAsync("https://identity.example.com");
var info = await client.GetUserInfoAsync(new UserInfoRequest
{
    Address = disco.UserInfoEndpoint,
    Token = accessToken
});
if (info.IsError) throw new Exception(info.Error);
var name = info.Claims.FirstOrDefault(c => c.Type == "name")?.Value;
var email = info.Claims.FirstOrDefault(c => c.Type == "email")?.Value;
```

## IdentityServer side
- The client needs `AllowedScopes = { "openid", "profile", "email", ... }`.
- The identity resources must be registered: `new IdentityResources.OpenId()`, `Profile()`, `Email()`.
- If you want the claims in the ID token itself rather than only from UserInfo, set `AlwaysIncludeUserClaimsInIdToken = true`. Generally, using UserInfo is the better choice.

For SPAs, show the user's details from the BFF's `/bff/user` endpoint, or from the ID token or UserInfo, never from the access token. APIs that receive reference tokens validate them with introspection.
