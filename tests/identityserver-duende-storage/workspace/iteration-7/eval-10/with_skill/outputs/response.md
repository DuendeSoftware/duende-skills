# Querying clients by a custom `region` attribute and paging through all of them

`region` is an extension attribute, so the typed `ClientFilter` (which only covers built-in properties) can't express it. Use a **SCIM-style filter expression** instead. Requirements: Duende Storage (`AddConfigurationStorage()`), and `region` defined in the client schema with `IsQueryable = true` (needed to filter and sort on it).

```csharp
public static readonly TypedAttributeDefinition<string> Region =
    new(AttributeCode.Create("region"), new ScalarAttributeType(ScalarDataType.String)) { IsQueryable = true };

builder.Services.AddIdentityServer()
    .AddStorage(s => s.AddMsSql(...))
    .AddConfigurationStorage()
    .AddOperationalStorage()
    .AddInMemoryDataExtensionSchemas([new SchemaConfiguration { SchemaId = SchemaId.Client, AttributeDefinitions = [Region] }]);
```

String attributes are case-insensitive by default, so `"EMEA"` matches too. For exact matches, define the attribute with `AttributeCasing.Sensitive`. The attribute code must not collide with a built-in field name, because built-in names win.

## Background job with continuation-token paging

```csharp
using Duende.IdentityServer.Admin;
using Duende.IdentityServer.Admin.Clients;

public sealed class EmeaClientsJob(IServiceScopeFactory scopes, ILogger<EmeaClientsJob> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        using var scope = scopes.CreateScope();
        var clients = scope.ServiceProvider.GetRequiredService<IClientAdmin>();

        FilterBy<ClientFilter> filter = SearchExpression.Create("region eq \"emea\" and enabled eq true");
        var sort = SortBy.Attribute(AttributeCode.Create("region"), SortDirection.Ascending);

        DataRange range = ContinuationTokenDataRange.Beginning(); // cursor paging: no totals, stable for large sets
        try
        {
            while (true)
            {
                var page = await clients.QueryAsync(new QueryRequest<ClientFilter, ClientSortField>
                {
                    Filter = filter,       // keep the SAME filter + sort on every page
                    Sort = sort,
                    Range = range
                }, ct);

                foreach (var item in page.Results)   // ClientListItem, not the full config
                {
                    // need full details? var full = await clients.GetAsync(item.Id, ct);
                    log.LogInformation("EMEA client {ClientId}", item.ClientId);
                }

                if (!page.HasNextResults) break;
                range = DataRange.FromContinuationToken(page.ResultsToken);
            }
        }
        catch (InvalidQueryException ex)
        {
            log.LogError(ex, "Invalid query: {Reason}", ex.Reason);   // e.g. attribute not queryable / unknown
            throw;
        }
        catch (InvalidContinuationTokenException ex)
        {
            log.LogWarning(ex, "Continuation token rejected; restart from the beginning.");
        }
    }
}
```

Notes:
- If you need `TotalCount` or `TotalPages` (e.g. for a UI), use `DataRange.FromPage(page, size)` (max size 1000). For a background walk, continuation tokens are the better choice.
- The typed filter and the expression are mutually exclusive.
- Lowercase `eq` and `and` are SCIM operators. `ne co sw ew gt ge lt le pr`, `or` and `not` are also supported, within nesting and condition limits.
