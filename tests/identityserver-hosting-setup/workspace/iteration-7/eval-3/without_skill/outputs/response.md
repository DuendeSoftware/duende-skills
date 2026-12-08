# ASP.NET Identity + IdentityServer

Add packages:

```xml
<PackageReference Include="Duende.IdentityServer.AspNetIdentity" Version="8.0.0" />
<PackageReference Include="Microsoft.AspNetCore.Identity.EntityFrameworkCore" Version="10.0.0" />
<PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
```

`Program.cs`:

```csharp
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddDbContext<ApplicationDbContext>(options =>
    options.UseSqlServer(builder.Configuration.GetConnectionString("DefaultConnection")));

// ASP.NET Identity must be registered BEFORE IdentityServer
builder.Services.AddIdentity<ApplicationUser, IdentityRole>()
    .AddEntityFrameworkStores<ApplicationDbContext>()
    .AddDefaultTokenProviders();

builder.Services.AddRazorPages();

builder.Services.AddIdentityServer(options =>
    {
        options.Events.RaiseErrorEvents = true;
        options.Events.RaiseFailureEvents = true;
        options.Events.RaiseSuccessEvents = true;
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddAspNetIdentity<ApplicationUser>();   // last

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();

app.Run();
```

`appsettings.json`:
```json
"ConnectionStrings": { "DefaultConnection": "Server=...;Database=Identity;..." }
```

Key points:
- `AddIdentity` before `AddIdentityServer` — `AddAspNetIdentity<T>()` reconfigures Identity's cookie to work with IdentityServer and plugs in a profile service/resource-owner validator based on `UserManager`/`IUserClaimsPrincipalFactory`.
- Don't call `UseAuthentication()` separately; `UseIdentityServer()` does it.
- Your login page should use `SignInManager<ApplicationUser>.PasswordSignInAsync`.
