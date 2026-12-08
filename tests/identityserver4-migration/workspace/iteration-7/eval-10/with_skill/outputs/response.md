# Migration checklist: IdentityServer4 v4.x → Duende IdentityServer v7 (EF Core, ASP.NET Identity, reverse proxy)

Since you're on v4.x, skip the v3 → v4 stage. Duende **v7 targets .NET 8 / EF Core 8.** The current major, v8, targets .NET 10 / EF Core 10 with the same steps. If you're upgrading anyway, consider going straight to v8.1.

## 0. Prepare (before changing any code)
1. **Run the Migration Analysis Tool.** Add `MigrationAnalysisController.cs` to the IS4 app, replace the `"scott"` authorization check with your own, and open `/MigrationAnalysis`. Record:
   - the .NET and IS4 versions
   - interactive vs. non-interactive client counts (for your license edition)
   - the **issuer**
   - the signing-key store and `kid`
   - the **Data Protection application name and repository**
   - your authentication schemes
2. Get a license key and choose your edition.
3. **Back up the database**, plus `tempkey.jwk` and the Data Protection key ring.
4. Note the `issuer` from your current production `/.well-known/openid-configuration`.

## 1. Framework and packages
5. `netcoreapp3.1` → `net8.0` (follow Microsoft's migration guides for 3.1→5→6→7→8).
6. Packages:
```xml
<PackageReference Include="Duende.IdentityServer.EntityFramework" Version="7.*" />
<PackageReference Include="Duende.IdentityServer.AspNetIdentity" Version="7.*" />
<PackageReference Include="Microsoft.AspNetCore.Identity.EntityFrameworkCore" Version="8.0.*" />
<PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="8.0.*" />
<PackageReference Include="Microsoft.EntityFrameworkCore.Design" Version="8.0.*" PrivateAssets="all" />
<PackageReference Include="Duende.IdentityModel" Version="7.*" /> <!-- if you used IdentityModel -->
```
7. Namespaces: `IdentityServer4.*` → `Duende.IdentityServer.*` and `IdentityModel` → `Duende.IdentityModel`, including `.cshtml` files and `_ViewImports.cshtml`.

## 2. Hosting code (minimal hosting)
```csharp
var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("Default");
var migrationsAssembly = typeof(Program).Assembly.FullName;

builder.Services.AddDbContext<ApplicationDbContext>(o => o.UseSqlServer(cs));
builder.Services.AddIdentity<ApplicationUser, IdentityRole>()
    .AddEntityFrameworkStores<ApplicationDbContext>()
    .AddDefaultTokenProviders();

builder.Services.AddDataProtection()
    .PersistKeysToDbContext<ApplicationDbContext>()      // or blob/file share
    .SetApplicationName("<value used by the old deployment>");

builder.Services.AddIdentityServer(options =>
    {
        options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
        options.IssuerUri = "https://identity.example.com"; // keep old issuer
    })
    .AddConfigurationStore(o => o.ConfigureDbContext = b => b.UseSqlServer(cs, s => s.MigrationsAssembly(migrationsAssembly)))
    .AddOperationalStore(o =>
    {
        o.ConfigureDbContext = b => b.UseSqlServer(cs, s => s.MigrationsAssembly(migrationsAssembly));
        o.EnableTokenCleanup = true;
    })
    .AddAspNetIdentity<ApplicationUser>();
    // AddDeveloperSigningCredential removed → automatic key management

builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto | ForwardedHeaders.XForwardedHost;
    o.KnownNetworks.Clear(); o.KnownProxies.Clear(); // or add your proxy IPs explicitly
});

var app = builder.Build();
app.UseForwardedHeaders();          // FIRST, before IdentityServer
app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();            // includes UseAuthentication
app.UseAuthorization();
app.MapRazorPages();                // or MapDefaultControllerRoute for MVC UI
app.Run();
```
(On v8.1, use `AddEntityFrameworkConfigurationStore`/`AddEntityFrameworkOperationalStore`. The old names are obsolete there.)

## 3. Key decisions, in this order
8. **Issuer:** keep it identical. Behind a proxy, forwarded headers (or an explicit `IssuerUri`) make sure the issuer uses the public `https://` host and not `http://internal:5000`.
9. **License key:** read it from a secret store or environment variable.
10. **Signing keys:** remove `AddDeveloperSigningCredential`. Use automatic key management (Standard add-on or Advanced), and keep the old key available with `AddValidationKey` until existing tokens expire. On Community or Lite, use `AddSigningCredential(cert)`.
11. **Data Protection:** set an explicit application name that matches the old discriminator, and use persistent, shared key storage. Otherwise grants, cookies and the `Keys` table can't be decrypted after the .NET upgrade.

## 4. Database
12. Generate migrations:
```bash
dotnet ef migrations add UpdateToDuende -c PersistedGrantDbContext -o Data/Migrations/IdentityServer/PersistedGrantDb
dotnet ef migrations add UpdateToDuende -c ConfigurationDbContext  -o Data/Migrations/IdentityServer/ConfigurationDb
```
   New items include the `Keys`, `ServerSideSessions`, `PushedAuthorizationRequests` and `IdentityProviders` tables, and new `Clients` columns (DPoP, PAR, `InitiateLoginUri`, ...). RedirectUri is shortened from 2000 to 400 characters.
13. Your ASP.NET Identity context: generate a migration for the EF 8 / Identity schema changes too, and review it.
14. Review all migrations, test them on a copy of the database, stop all instances (no rolling upgrade on a shared DB), and apply.

## 5. ASP.NET Identity integration and UI
15. `AddAspNetIdentity<TUser>()` works the same way. Check custom `IProfileService` and `IResourceOwnerPasswordValidator` implementations for interface changes.
16. UI: update the Quickstart UI (namespaces, `request.Client.ClientId`, `ScopesValuesConsented`, `GetAllUserGrantsAsync`), or scaffold a fresh one with `dotnet new install Duende.Templates && dotnet new duende-is-ui` and port your customizations.
17. Update external auth handlers (Google, WS-Fed, SAML) to the versions for .NET 8.

## 6. Reverse proxy checks
18. The proxy forwards `X-Forwarded-Proto/Host/For`, `UseForwardedHeaders` runs first, and `KnownProxies`/`KnownNetworks` are configured.
19. Cookies: `SameSite=None` needs HTTPS to be detected correctly. Large headers (cookies, tokens) may need a bigger proxy buffer, for example nginx `proxy_buffer_size`.
20. All nodes share the Data Protection keys and the operational store.

## 7. Verify
21. In `/.well-known/openid-configuration`, the issuer is unchanged, all endpoints are `https://` public URLs, and the JWKS contains both the new and old keys.
22. Test end to end: login (local and external), consent, logout, client credentials, refresh of tokens issued *before* the migration, and API validation.
23. Check the logs for license, key-management and Data Protection warnings.
24. After the token lifetimes have passed, remove the old validation key.
