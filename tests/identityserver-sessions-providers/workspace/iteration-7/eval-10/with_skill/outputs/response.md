# Per-sign-in session metadata (not claims)

Put the metadata in `AuthenticationProperties.Items`. The items are serialized into the server-side `AuthenticationTicket`, protected with Data Protection, and stay inside IdentityServer. Unlike claims, they are **never issued in tokens**.

## Writing: plain `HttpContext.SignInAsync`

```csharp
var isuser = new IdentityServerUser(user.SubjectId) { DisplayName = user.Username };

var props = new AuthenticationProperties();
props.Items["device_name"] = Request.Headers.UserAgent.ToString(); // or a device name from your UI
props.Items["region"] = "eu-west";

await HttpContext.SignInAsync(isuser, props);
```

## Writing: ASP.NET Identity

```csharp
var props = new AuthenticationProperties { IsPersistent = Input.RememberLogin };
props.Items["device_name"] = deviceName;
props.Items["region"] = region;

await _signInManager.SignInWithClaimsAsync(user, props, additionalClaims: []);
```

`PasswordSignInAsync` doesn't accept properties. If you use it, override `SignInWithClaimsAsync` in a custom `SignInManager` to inject the metadata:

```csharp
public class MetadataSignInManager<TUser>(
    UserManager<TUser> um, IHttpContextAccessor ctx, IUserClaimsPrincipalFactory<TUser> f,
    IOptions<IdentityOptions> o, ILogger<SignInManager<TUser>> l,
    IAuthenticationSchemeProvider s, IUserConfirmation<TUser> c)
    : SignInManager<TUser>(um, ctx, f, o, l, s, c) where TUser : class
{
    public override Task SignInWithClaimsAsync(TUser user, AuthenticationProperties? props,
        IEnumerable<Claim> additionalClaims)
    {
        props ??= new AuthenticationProperties();
        var http = Context;
        props.Items["device_name"] = http.Request.Headers.UserAgent.ToString();
        props.Items["region"] = http.Request.Headers["X-Region"].ToString();
        return base.SignInWithClaimsAsync(user, props, additionalClaims);
    }
}

// Program.cs
builder.Services.AddIdentity<ApplicationUser, IdentityRole>()
    .AddEntityFrameworkStores<ApplicationDbContext>()
    .AddSignInManager<MetadataSignInManager<ApplicationUser>>();
```

## Reading through `ISessionManagementService`

```csharp
public class SessionsViewer(ISessionManagementService sessions)
{
    public async Task<IEnumerable<object>> ForUser(string subjectId)
    {
        var result = await sessions.QuerySessionsAsync(new SessionQuery
        {
            SubjectId = subjectId,
            CountRequested = 25
        });

        return result.Results.Select(s => new
        {
            s.SessionId, s.DisplayName, s.Created, s.Expires, s.ClientIds,
            Device = s.AuthenticationTicket.Properties.Items.TryGetValue("device_name", out var d) ? d : null,
            Region = s.AuthenticationTicket.Properties.Items.TryGetValue("region", out var r) ? r : null
        });
    }
}
```

## Query limitations
- Custom items are **not indexed**, so you can't filter `SessionQuery` by device or region. Query by subject id, session id or display name first (display name requires `UserDisplayNameClaimType`), then filter the decoded tickets in memory and page through the results with `ResultsToken`.
- Reading an item means decrypting the ticket, which costs more than reading index fields. Keep pages small.
- Server-side sessions must be enabled with a durable store, and Data Protection keys must be shared across instances so tickets can be decrypted.
- The values aren't claims, so they don't appear in id or access tokens, the userinfo endpoint or `User.Claims` downstream. They are still personal data inside the ticket, so treat the store accordingly.
