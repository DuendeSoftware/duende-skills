# Custom 'cost_center' integer property on clients

IdentityServer's `Client.Properties` is a `Dictionary<string,string>`, so the value is stored as a string. Validation is up to you. Define the schema in code and enforce it in your admin layer:

```csharp
public static class ClientPropertySchema
{
    public static readonly Dictionary<string, Func<string, bool>> Rules = new()
    {
        ["cost_center"] = v => int.TryParse(v, out var n) && n > 0
    };

    public static IEnumerable<string> Validate(IDictionary<string,string> props) =>
        Rules.Where(r => !props.TryGetValue(r.Key, out var v) || !r.Value(v))
             .Select(r => $"Property '{r.Key}' is missing or invalid (expected positive integer).");
}

app.MapPut("/admin/clients/{id}/cost-center", async (string id, int costCenter, ConfigurationDbContext db) =>
{
    var client = await db.Clients.Include(c => c.Properties).SingleOrDefaultAsync(c => c.ClientId == id);
    if (client is null) return Results.NotFound();
    var p = client.Properties.FirstOrDefault(x => x.Key == "cost_center");
    if (p is null) client.Properties.Add(new() { Key = "cost_center", Value = costCenter.ToString() });
    else p.Value = costCenter.ToString();
    var errors = ClientPropertySchema.Validate(client.Properties.ToDictionary(x => x.Key, x => x.Value)).ToList();
    if (errors.Any()) return Results.ValidationProblem(new() { ["cost_center"] = errors.ToArray() });
    await db.SaveChangesAsync();
    return Results.NoContent();
}).RequireAuthorization("admin");
```
Read it at runtime with `int.Parse(client.Properties["cost_center"])`. If Duende Storage has a schema registration API for extended properties, register `cost_center` there as a required integer. The admin API would then reject invalid values for you.
