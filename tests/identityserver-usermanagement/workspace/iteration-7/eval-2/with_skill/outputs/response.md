# Production SMTP OTP dispatcher

User Management is passwordless-first. The default email OTP flow only works once an `IOtpDispatcher` is registered. The built-in SMTP dispatcher is set up with `UseSmtpOtpDispatcher` inside `AddUserManagement(... Authentication(...))`.

Packages: on IdentityServer 8.1+ User Management is included in `Duende.IdentityServer`. On 8.0 add `Duende.UserManagement.IdentityServer8`. You also need a storage provider, e.g. `Duende.Storage.PostgreSql`.

## appsettings.json (keep secrets in user-secrets / Key Vault / environment variables)
```json
{
  "Smtp": {
    "Host": "smtp.sendgrid.net",
    "Port": 587,
    "EnableSsl": true,
    "FromEmail": "noreply@example.com",
    "FromName": "Example Identity"
  }
}
```

## Program.cs
```csharp
using Duende.IdentityServer.Models;
using Npgsql;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddSingleton(_ => NpgsqlDataSource.Create(builder.Configuration.GetConnectionString("Users")!));

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddStorage(storage => storage.AddPostgreSql())
    .AddUserManagement(options =>
    {
        options.Authentication(auth => auth.UseSmtpOtpDispatcher(smtp =>
        {
            var cfg = builder.Configuration.GetSection("Smtp");
            smtp.Host = cfg["Host"]!;                          // required
            smtp.Port = cfg.GetValue("Port", 587);             // default 1025, so set it explicitly
            smtp.EnableSsl = cfg.GetValue("EnableSsl", true);  // default true
            smtp.FromEmail = cfg["FromEmail"]!;                // required
            smtp.FromName = cfg["FromName"]!;                  // required
            // Optional: Domain, SubjectTemplate, PlainTextTemplate, HtmlTemplate
            // smtp.SubjectTemplate = "Your sign-in code";
        }));
        // or simply: builder.Configuration.GetSection("Smtp").Bind(smtp)
    });

builder.Services.AddRazorPages();

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.Run();
```

## Production checklist
- **Port**: the default is 1025, a dev mail catcher such as Mailpit/smtp4dev. Set 587 (STARTTLS) or 465.
- **TLS**: keep `EnableSsl = true`.
- **Required fields**: `Host`, `FromEmail` and `FromName` must be set.
- Set up SPF/DKIM/DMARC for the sending domain so codes don't land in spam.
- Customize the subject and plain/HTML templates for your brand. See the SMTP sender reference: https://docs.duendesoftware.com/identityserver/identity/user-management/reference/smtp-otp-sender/
- Storage schema: run `IStorageInstanceSchema.MigrateAsync()` as a deployment step.
- For local development use a mail catcher on port 1025, or a custom `IOtpDispatcher` that writes codes to the console.
- If you need SMS, or an email API instead of SMTP, implement `IOtpDispatcher` (`CanDispatch` + `DispatchAsync(address, otp, expiresAfter, ct)`) and register it.
