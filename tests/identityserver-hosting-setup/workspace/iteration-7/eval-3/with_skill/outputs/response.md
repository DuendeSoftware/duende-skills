# ASP.NET Identity + IdentityServer

Packages:
```bash
dotnet add package Duende.IdentityServer.AspNetIdentity
dotnet add package Microsoft.AspNetCore.Identity.EntityFrameworkCore
dotnet add package Microsoft.EntityFrameworkCore.SqlServer
```

`Program.cs`:
```csharp
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddDbContext<ApplicationDbContext>(o =>
    o.UseSqlServer(builder.Configuration.GetConnectionString("DefaultConnection")));

// 1. ASP.NET Identity (user store)
builder.Services.AddIdentity<ApplicationUser, IdentityRole>()
    .AddEntityFrameworkStores<ApplicationDbContext>()
    .AddDefaultTokenProviders();

// 2. IdentityServer, bridged to ASP.NET Identity
builder.Services.AddIdentityServer(options =>
    {
        options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddAspNetIdentity<ApplicationUser>();   // must come after AddIdentity

builder.Services.AddRazorPages();

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();   // includes UseAuthentication
app.UseAuthorization();

app.MapRazorPages();
app.Run();
```

What `AddAspNetIdentity<ApplicationUser>()` registers:
- `IProfileService` – uses `IUserClaimsPrincipalFactory` to put user claims in tokens
- `IResourceOwnerPasswordValidator` – validates passwords via `UserManager`
- A wrapping `IUserClaimsPrincipalFactory` that calls your/previously-registered factory and adds IdentityServer claims (e.g. `sub`, `amr`, `idp`)

Notes:
- Call **both** `AddIdentity` and `AddAspNetIdentity`.
- If you have a custom `IUserClaimsPrincipalFactory<ApplicationUser>`, register it *before* `AddAspNetIdentity`.
- Your login UI should sign in via `SignInManager<ApplicationUser>`.
- `IsActiveAsync` returns `true` by default; override `ProfileService<ApplicationUser>.IsUserActiveAsync` to disable users.
- Alternative starting point: `dotnet new duende-is-aspid -n IdentityServer`.
