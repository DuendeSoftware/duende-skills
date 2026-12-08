# Per-sign-in session metadata (not claims)

Use `AuthenticationProperties.Items`. These are serialized into the authentication ticket, which server-side sessions store in the session record. They are never issued as claims in tokens or on `/userinfo`.

## Plain `HttpContext.SignInAsync`

```csharp
var user = new IdentityServerUser(subjectId)
{
    DisplayName = username,
    AuthenticationTime = DateTime.UtcNow
};

var props = new AuthenticationProperties
{
    IsPersistent = model.RememberMe
};
props.Items["device_name"] = Request.Headers.UserAgent.ToString();
props.Items["region"] = geo.LookupRegion(HttpContext.Connection.RemoteIpAddress);

await HttpContext.SignInAsync(user, props);
```

## ASP.NET Identity

`SignInManager.PasswordSignInAsync` doesn't take properties. Validate the password first, then sign in with properties:

```csharp
var user = await _userManager.FindByNameAsync(model.Username);
if (user != null)
{
    var check = await _signInManager.CheckPasswordSignInAsync(user, model.Password, lockoutOnFailure: true);
    if (check.Succeeded)
    {
        var props = new AuthenticationProperties { IsPersistent = model.RememberMe };
        props.Items["device_name"] = deviceName;
        props.Items["region"] = region;

        await _signInManager.SignInAsync(user, props, authenticationMethod: "pwd");
    }
}
```

For external logins, set the items on the properties you pass when you sign in after the callback, using `SignInWithClaimsAsync(user, props, claims)`.

## Reading it back

```csharp
var result = await _sessionManagementService.QuerySessionsAsync(new SessionQuery
{
    CountRequested = 25,
    SubjectId = subjectId
});

foreach (var s in result.Results)
{
    s.AuthenticationTicket.Properties.Items.TryGetValue("device_name", out var device);
    s.AuthenticationTicket.Properties.Items.TryGetValue("region", out var region);
    // s.SessionId, s.Created, s.Renewed, s.Expires, s.ClientIds ...
}
```

`SessionQuery` results expose the decrypted ticket, which gives you its `Properties.Items`.

## Query limitations
- You can only filter by `SubjectId`, `SessionId` and `DisplayName`. You can't query by `device_name` or `region`, because the items are inside the encrypted ticket blob. Filtering on them means loading the sessions and filtering in memory, or keeping your own side table keyed by session key or `sid`.
- Keep the items small, because they grow every session row. Items with a `.` prefix are reserved by ASP.NET Core, so don't use that prefix.
- Updates only happen when the ticket is renewed or re-issued. The values reflect the state at sign-in.
- Avoid putting PII here unless you need it. It is encrypted at rest only through Data Protection.
