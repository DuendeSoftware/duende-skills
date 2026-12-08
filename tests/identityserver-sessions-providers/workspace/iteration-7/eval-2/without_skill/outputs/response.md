# Admin session endpoints with ISessionManagementService

First enable server-side sessions with a persistent store:

```csharp
builder.Services.AddIdentityServer()
    // ...
    .AddOperationalStore(o => o.ConfigureDbContext = b => b.UseSqlServer(connectionString))
    .AddServerSideSessions();

builder.Services.AddAuthorization(o =>
    o.AddPolicy("admin", p => p.RequireRole("admin")));
```

## Endpoints

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

var admin = app.MapGroup("/admin/sessions").RequireAuthorization("admin");

// (1) First page of 10, optionally filtered
// (2) Next page: pass back ResultsToken and RequestPriorResults=false
admin.MapGet("/", async (
    ISessionManagementService sessions,
    string? filter,
    string? resultsToken,
    bool? previous) =>
{
    var result = await sessions.QuerySessionsAsync(new SessionQuery
    {
        CountRequested = 10,
        SubjectId = null,
        SessionId = null,
        DisplayName = filter,
        ResultsToken = resultsToken,           // null => first page
        RequestPriorResults = previous ?? false // true => previous page
    });

    return Results.Ok(new
    {
        result.CurrentPage,
        result.TotalPages,
        result.TotalCount,
        result.HasNextResults,
        result.HasPrevResults,
        result.ResultsToken,   // send this back to get the next page
        Sessions = result.Results.Select(s => new
        {
            s.SubjectId, s.SessionId, s.DisplayName,
            s.Created, s.Renewed, s.Expires,
            s.ClientIds
        })
    });
});

// (3) Revoke everything for a user, except consents
admin.MapDelete("/{subjectId}", async (ISessionManagementService sessions, string subjectId) =>
{
    await sessions.RemoveSessionsAsync(new RemoveSessionsContext
    {
        SubjectId = subjectId,
        RemoveServerSideSession = true,
        SendBackchannelLogoutNotification = true,
        RevokeTokens = true,     // refresh and reference tokens
        RevokeConsents = false   // keep the user's consents
    });
    return Results.NoContent();
});
```

The flow in code:

```csharp
var page1 = await sessions.QuerySessionsAsync(new SessionQuery { CountRequested = 10 });
if (page1.HasNextResults)
{
    var page2 = await sessions.QuerySessionsAsync(new SessionQuery
    {
        CountRequested = 10,
        ResultsToken = page1.ResultsToken,
        RequestPriorResults = false
    });
}
```

Notes:
- `RemoveSessionsContext` also has `SessionId` and `ClientIds` if you want to narrow what gets removed.
- Back-channel logout only reaches clients that have a `BackChannelLogoutUri` configured.
- Protect these endpoints with a strong admin policy.
