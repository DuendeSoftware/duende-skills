# Adding Duende User Management (email OTP + SQLite)

Requirements: .NET 10 (you're on `net10.0`). You're on IdentityServer **8.0.0**, so add the User Management package. On 8.1+ it's already part of `Duende.IdentityServer`.

## Packages

```bash
dotnet add package Duende.UserManagement.IdentityServer8   # 8.0 only, not needed on 8.1+
dotnet add package Duende.Storage.Sqlite
```

```xml
<ItemGroup>
  <PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
  <PackageReference Include="Duende.UserManagement.IdentityServer8" Version="*" />
  <PackageReference Include="Duende.Storage.Sqlite" Version="*" />
</ItemGroup>
```

## appsettings.json

```json
{
  "ConnectionStrings": { "Users": "Data Source=users.db" },
  "Smtp": {
    "Host": "smtp.example.com",
    "Port": 587,
    "EnableSsl": true,
    "FromEmail": "noreply@example.com",
    "FromName": "MyApp"
  }
}
```

## Program.cs (8.1+ API shape: storage on the IdentityServer builder)

```csharp
using Duende.IdentityServer.Models;
using Duende.UserManagement.Authentication.Otp;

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
    // Pick the storage provider here, NOT inside AddUserManagement
    .AddStorage(storage => storage.AddSqlite(o =>
        o.ConnectionString = builder.Configuration.GetConnectionString("Users")!))
    .AddUserManagement(options =>
    {
        // Email OTP is the default passwordless flow. It needs a dispatcher to send codes.
        options.Authentication(auth => auth.UseSmtpOtpDispatcher(smtp =>
            builder.Configuration.GetSection("Smtp").Bind(smtp)));
    });

// Development alternative: log codes to the console instead of using SMTP
if (builder.Environment.IsDevelopment())
{
    builder.Services.AddSingleton<IOtpDispatcher, ConsoleOtpDispatcher>();
}

builder.Services.AddRazorPages();

var app = builder.Build();

// The schema is NOT created automatically. This is document storage, so no EF migrations, but the tables still have to be created.
using (var scope = app.Services.CreateScope())
{
    var schemaFactory = scope.ServiceProvider.GetRequiredService<IStorageInstanceSchemaFactory>();
    var schema = await schemaFactory.GetStorageInstanceSchema(CancellationToken.None);
    await schema.MigrateAsync(CancellationToken.None);
}

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();     // no separate UseAuthentication()
app.UseAuthorization();
app.MapUserManagement();     // UM endpoints (e.g. passkeys JS), if you use them later
app.MapRazorPages();

app.Run();

public class ConsoleOtpDispatcher : IOtpDispatcher
{
    public bool CanDispatch(OtpAddress address) => true;
    public Task DispatchAsync(OtpAddress address, PlainTextOtp otp, TimeSpan expiresAfter, CancellationToken ct)
    {
        Console.WriteLine($"OTP for {address}: {otp.Text} (expires in {expiresAfter})");
        return Task.CompletedTask;
    }
}
// Config class unchanged
```

### On IdentityServer 8.0
In 8.0 the store is registered inside `AddUserManagement` instead:
```csharp
.AddUserManagement(um =>
{
    um.AddSqliteStore("Data Source=users.db");
    um.Authentication(auth => auth.UseSmtpOtpDispatcher(s => builder.Configuration.GetSection("Smtp").Bind(s)));
});
```
Migrate it at startup with `IDatabaseSchema.MigrateAsync`. Upgrading to 8.1 is recommended.

## Notes
- `AddUserManagement` registers the `IProfileService`, so `email`/`name` claims flow into tokens for the `email`/`profile` scopes.
- Users are created on their first OTP sign-in (by `email`, which is unique in the built-in profile schema).
- Use SQLite for development and tests. In production use PostgreSQL, SQL Server or Oracle, and run migrations as a deployment step rather than at startup.
- You need Razor pages at `/Account/Login` and `/Account/Logout` that drive the OTP flow.
