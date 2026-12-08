# Why `department` never reaches the access token

IdentityServer only issues user claims that a requested resource asks for. When you call `context.AddRequestedClaims(claims)`, the claims are filtered against `context.RequestedClaimTypes`. That list is built from the `UserClaims` of the `IdentityResource`, `ApiScope` and `ApiResource` resolved for the request.

In your config, `new ApiScope("api1", "My API")` has no `UserClaims`. So `department` is never requested and gets filtered out, even though your profile service emits it.

## Fix: declare the claim on the scope the client requests

```csharp
public static IEnumerable<ApiScope> ApiScopes =>
[
    new ApiScope("api1", "My API")
    {
        UserClaims = { "department" }
    }
];
```

Or, if you use an `ApiResource` (the claim then appears only when that resource or its scopes are requested):

```csharp
new ApiResource("api1-resource", "My API")
{
    Scopes = { "api1" },
    UserClaims = { "department" }
}
```

Also check that:

1. The client has `api1` in `AllowedScopes` (your `interactive` client does) and actually requests it (`scope=openid profile api1`).
2. Your profile service is registered and actually used. Call `AddProfileService<YourProfileService>()` after `AddTestUsers(...)`, because `AddTestUsers` registers its own `TestUserProfileService`. Your Program.cs registers no custom profile service at all.
3. The service uses `AddRequestedClaims`:

```csharp
public override async Task GetProfileDataAsync(ProfileDataRequestContext context)
{
    var user = await _users.FindBySubjectIdAsync(context.Subject.GetSubjectId());
    context.AddRequestedClaims([ new Claim("department", user.Department) ]);
}
```

```csharp
builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)
    .AddProfileService<ApplicationProfileService>();
```

## Diagnosing

- Turn on `Debug` logging for `Duende.IdentityServer`. The profile service logs the requested and the issued claim types, so you can see whether `department` was filtered out or never emitted.
- Put a breakpoint in `GetProfileDataAsync` with `Caller == ClaimsProviderAccessToken` and look at `context.RequestedClaimTypes`.
- If `department` must be in every access token whatever the scopes, add it with `context.IssuedClaims.Add(...)`, which bypasses the filter. Prefer declaring it on the scope, though.
- On the API side, set `MapInboundClaims = false` so the claim reads cleanly. Custom claim types like `department` aren't renamed, but `sub` and `role` are.
