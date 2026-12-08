# Adding Duende User Management (email OTP + SQLite)

## Packages
```xml
<PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
<PackageReference Include="Duende.UserManagement" Version="1.*" />
<PackageReference Include="Duende.UserManagement.Storage.Sqlite" Version="1.*" />
```
(Exact package names may differ; check NuGet for the `Duende.UserManagement*` packages matching your IdentityServer version.)

## Program.cs
```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddUserManagement(um =>
    {
        um.Authentication.EnableEmailOtp = true;   // passwordless
        um.Authentication.EnablePassword = false;
    })
    .AddSqliteStore(builder.Configuration.GetConnectionString("UserManagement")!);

// Development: log OTP codes to console. Use SMTP in production.
builder.Services.AddSingleton<IOtpEmailDispatcher, ConsoleOtpEmailDispatcher>();

builder.Services.AddRazorPages();

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.Run();
```

## appsettings.json
```json
"ConnectionStrings": { "UserManagement": "Data Source=usermanagement.db" }
```

## Notes
- The store is registered on the builder (chained), not inside the options lambda.
- Ensure the schema is created on startup (the store creates/migrates the SQLite DB, or call the provided migration/EnsureCreated helper).
- Provide login pages that request an OTP by email and verify the code, then sign in with `HttpContext.SignInAsync` using an `IdentityServerUser`.
- Rate-limit OTP requests and keep codes short-lived (e.g., 5–10 minutes).
