# SQLite in-memory tests: "Table __schema_info is missing"

With `Data Source=:memory:`, **each new connection gets a brand-new, empty database**. The schema is created on one connection, and the store then opens another connection and finds nothing. Fixes:

1. **Keep one connection open** for the life of the test, and share it:
```csharp
var conn = new SqliteConnection("Data Source=:memory:");
conn.Open(); // keep open until the test is disposed
```
   Or use a **shared-cache named in-memory DB** plus a "keep-alive" connection:
   `Data Source=ids-test-{Guid};Mode=Memory;Cache=Shared`
2. **Apply the schema** (run the migrator or schema creation) on startup in the test host, before any request.

```csharp
public class IdsFactory : WebApplicationFactory<Program>
{
    private readonly string _cs = $"Data Source=ids-{Guid.NewGuid():N};Mode=Memory;Cache=Shared";
    private SqliteConnection? _keepAlive;

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        _keepAlive = new SqliteConnection(_cs);
        _keepAlive.Open();
        builder.UseSetting("ConnectionStrings:IdentityServer", _cs);
        builder.UseEnvironment("Development"); // so the app migrates/creates schema on startup
    }

    protected override void Dispose(bool disposing)
    {
        base.Dispose(disposing);
        _keepAlive?.Dispose();
    }
}
```
Use a unique name per test class to isolate tests. Alternatively, use a temp file (`Data Source={Path.GetTempFileName()}`) and delete it afterwards. That's simpler and avoids connection-lifetime problems.
