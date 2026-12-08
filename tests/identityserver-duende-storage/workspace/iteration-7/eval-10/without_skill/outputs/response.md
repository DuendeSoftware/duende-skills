# Listing clients by custom property, with paging, in a background job

With the EF Core configuration store, client properties live in the `ClientProperties` table. Query and page with keyset or offset paging:

```csharp
public class EmeaClientJob(IServiceScopeFactory scopes, ILogger<EmeaClientJob> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        using var scope = scopes.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<ConfigurationDbContext>();
        const int pageSize = 100;
        int lastId = 0;
        while (!ct.IsCancellationRequested)
        {
            var page = await db.Clients.AsNoTracking()
                .Where(c => c.Enabled && c.Id > lastId &&
                            c.Properties.Any(p => p.Key == "region" && p.Value == "emea"))
                .OrderBy(c => c.Properties.Where(p => p.Key == "region").Select(p => p.Value).FirstOrDefault())
                .ThenBy(c => c.Id)
                .Take(pageSize)
                .Select(c => new { c.Id, c.ClientId, c.ClientName })
                .ToListAsync(ct);
            if (page.Count == 0) break;
            foreach (var c in page) log.LogInformation("EMEA client {ClientId}", c.ClientId);
            lastId = page[^1].Id;
        }
    }
}
builder.Services.AddHostedService<EmeaClientJob>();
```
Every row in this filter has region `emea`, so sorting by region is effectively constant and the tiebreaker (`Id`) gives stable paging. If Duende Storage's `IClientAdmin` has a query API with filters, sorting and continuation tokens, use the equivalent: filter `region == "emea"` and `enabled == true`, sort by `region`, and loop until the continuation token is null.
