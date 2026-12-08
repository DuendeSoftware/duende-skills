# Fixing the 8.1 build errors

## 1. Custom IServerSideSessionStore
8.1 changes the interface. Methods take a `CancellationToken` (some already did), and query results and paging types changed shape. Let the IDE regenerate the members ("Implement interface"), then fix each method:

```csharp
public Task<QueryResult<UserSession>> QuerySessionsAsync(SessionQuery? filter = null, CancellationToken ct = default)
{
    // build the page; populate the result properties as defined in 8.1
}
```
Forward `ct` to your data access. Copy the reference implementation from the EF `ServerSideSessionStore` in the 8.1 source to match the paging semantics.

## 2. Razor page using `HasPrevResults`
The `QueryResult<T>` paging property was renamed. `HasPrevResults` is now `HasPreviousResults`:

```cshtml
@if (Model.UserSessions.HasPreviousResults) { <a asp-route-prev="true" ...>Prev</a> }
```
Update the matching code-behind and token names in the same way (for example `ResultsToken`, `CurrentPage`). Compare with the 8.1 quickstart UI `ServerSideSessions` page.

## 3. Obsolete warnings on AddConfigurationStore / AddOperationalStore
8.1 marks the old overloads `[Obsolete]`, and `TreatWarningsAsErrors` turns that into an error. Switch to the overloads the warning text points to, usually generic or DbContext-typed registrations or a new options shape. For example:

```csharp
idsrv.AddConfigurationStore<ConfigurationDbContext>(o => o.ConfigureDbContext = b => b.UseSqlServer(cs))
     .AddOperationalStore<PersistedGrantDbContext>(o => o.ConfigureDbContext = b => b.UseSqlServer(cs));
```
Follow the exact replacement named in the obsolete message. As a temporary workaround, you can exclude that one warning ID with `<WarningsNotAsErrors>CS0618</WarningsNotAsErrors>` or `#pragma warning disable`. Fix it properly rather than suppressing it globally.

Then rebuild and run the tests, especially the session management UI and back-channel logout.
