# Admin session endpoints with `ISessionManagementService`

You need server-side sessions enabled (`.AddServerSideSessions()`, backed by a durable store such as the EF operational store). `ISessionManagementService` is then available through DI.

```csharp
// Program.cs
builder.Services.AddIdentityServer(o =>
    {
        o.ServerSideSessions.UserDisplayNameClaimType = "name"; // optional: enables DisplayName filtering
    })
    // ... clients/resources
    .AddOperationalStore(o => o.ConfigureDbContext = b => b.UseSqlServer(connectionString))
    .AddServerSideSessions();

builder.Services.AddAuthorization(o =>
    o.AddPolicy("admin", p => p.RequireRole("admin")));
```

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Duende.IdentityServer.Stores;

var admin = app.MapGroup("/admin/sessions").RequireAuthorization("admin");

// (1) First page of 10 and (2) the next page via ResultsToken
admin.MapGet("/", async (ISessionManagementService sessions,
    string? resultsToken, bool previous = false, string? subjectId = null) =>
{
    var result = await sessions.QuerySessionsAsync(new SessionQuery
    {
        CountRequested = 10,
        ResultsToken = resultsToken,      // null => first page
        RequestPriorResults = previous,   // true + token => previous page
        SubjectId = subjectId
    });

    return Results.Ok(new
    {
        result.ResultsToken,          // pass back to get the next page
        result.HasNextResults,
        result.HasPrevResults,
        result.TotalCount,
        result.TotalPages,
        result.CurrentPage,
        Sessions = result.Results.Select(s => new
        {
            s.SubjectId, s.SessionId, s.DisplayName,
            s.Created, s.Renewed, s.Expires, s.ClientIds
        })
    });
});

// (3) Terminate all sessions for a user: back-channel logout yes, consents no
admin.MapDelete("/{subjectId}", async (ISessionManagementService sessions, string subjectId) =>
{
    await sessions.RemoveSessionsAsync(new RemoveSessionsContext
    {
        SubjectId = subjectId,
        RemoveServerSideSession = true,           // default true
        RevokeTokens = true,                      // refresh + reference tokens (default true)
        SendBackchannelLogoutNotification = true, // to clients with BackChannelLogoutUri (default true)
        RevokeConsents = false                    // default is true, so turn it off explicitly
    });
    return Results.NoContent();
});
```

Inside a service class, the explicit paging looks like this:

```csharp
public class SessionAdmin(ISessionManagementService sessionManagementService)
{
    public async Task Demo()
    {
        var page1 = await sessionManagementService.QuerySessionsAsync(new SessionQuery { CountRequested = 10 });
        var page2 = await sessionManagementService.QuerySessionsAsync(new SessionQuery
        {
            ResultsToken = page1.ResultsToken,
            CountRequested = 10
        });
    }
}
```

Notes:
- The four flags on `RemoveSessionsContext` all default to `true`, so `RevokeConsents = false` is the one you must set. Back-channel notifications only go to clients that have a `BackChannelLogoutUri` configured.
- `QuerySessionsAsync` filters on subject id, session id and display name, using a partial-text match. For plain listing without filters, `GetSessionsAsync` on the session store is faster.
- JWT access tokens can't be revoked; they stay valid until they expire, so keep their lifetimes short.
- Protect these endpoints with a strong admin authorization policy.
