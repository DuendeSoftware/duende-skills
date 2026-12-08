# Random logouts across 3 BFF instances

There are two independent causes, and you probably need to fix both.

## 1. Data Protection keys aren't shared (the main cause)
The auth cookie (and the OIDC correlation and nonce cookies) is encrypted with ASP.NET Core Data Protection. By default, each instance generates its own key ring, so a cookie issued by instance A can't be decrypted by B. B sees an anonymous user, and the user appears logged out.

Fix: share and protect one key ring, with the same application name everywhere.

```csharp
builder.Services.AddDataProtection()
    .SetApplicationName("my-bff")
    .PersistKeysToAzureBlobStorage(new Uri(builder.Configuration["DataProtection:BlobUri"]!), new DefaultAzureCredential())
    .ProtectKeysWithAzureKeyVault(new Uri(builder.Configuration["DataProtection:KeyUri"]!), new DefaultAzureCredential());

// or, with a database:
// builder.Services.AddDataProtection()
//     .SetApplicationName("my-bff")
//     .PersistKeysToDbContext<DataProtectionKeysDbContext>();
```

## 2. Server-side sessions in memory
If you use `.AddServerSideSessions()` without a persistent store, each node keeps its own in-memory sessions. The cookie only holds a session ID, so another node can't find the session. Sessions are also lost on restart. Use a shared store:

```csharp
builder.Services.AddBff()
    .ConfigureOpenIdConnect(/* ... */)
    .AddEntityFrameworkServerSideSessions(options =>
        options.UseSqlServer(builder.Configuration.GetConnectionString("BffSessions")))
    .AddSessionCleanupBackgroundProcess();
```

(Package `Duende.BFF.EntityFramework`, then run `dotnet ef migrations add UserSessions -c SessionDbContext` and `dotnet ef database update`.)

## Full sketch

```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddDataProtection()
    .SetApplicationName("my-bff")
    .PersistKeysToDbContext<DataProtectionKeysDbContext>();

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = "https://idp.example.com";
        options.ClientId = "spa-bff-client";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.SaveTokens = true;
        options.Scope.Add("offline_access");
    })
    .AddEntityFrameworkServerSideSessions(o =>
        o.UseSqlServer(builder.Configuration.GetConnectionString("BffSessions")))
    .AddSessionCleanupBackgroundProcess();

builder.Services.AddAuthorization();

var app = builder.Build();
app.UseForwardedHeaders();   // behind a load balancer
app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();
app.Run();
```

Sticky sessions only hide the problem: restarts and failover still log users out. Use shared keys and a shared session store instead. Also upgrade all nodes together when the session schema changes.
