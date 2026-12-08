# IdentityServer + User Management: claims in tokens

When you call `AddUserManagement()` on the IdentityServer builder, it automatically:
- registers an `IProfileService` (`UserManagementProfileService`) that issues claims from the user's profile attributes based on the requested scopes/identity resources
- handles the login/logout flows and checks whether the user is active

The built-in mapping:
- `openid` → `sub`
- `profile` → `name`, `given_name`, `family_name`
- `email` → `email`. `email_verified` is **not** in the built-in schema. Add it with `OidcStandardAttributes.EmailVerified` and set it yourself.

For **custom attributes**, (1) add them to the profile schema and (2) expose them through an identity resource whose `UserClaims` contain the attribute code. Only **scalar** attributes become claims.

## Program.cs
```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

var department = new AttributeDefinition
{
    Code = AttributeCode.Create("department"),
    AttributeType = new ScalarAttributeType(ScalarDataType.String),
    Description = AttributeDescription.Create("The department the user belongs to.")
};
var employeeId = new AttributeDefinition
{
    Code = AttributeCode.Create("employee_id"),
    AttributeType = new ScalarAttributeType(ScalarDataType.String),
    Description = AttributeDescription.Create("Employee number.")
};

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    // Point IdentityServer at the account pages
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddStorage(storage => storage.AddSqlite(o => o.ConnectionString = "Data Source=users.db"))
    .AddUserManagement(options =>
    {
        options.Authentication(auth => auth.UseSmtpOtpDispatcher(smtp =>
            builder.Configuration.GetSection("Smtp").Bind(smtp)));
    })
    // Keep email/name and add the custom attributes plus email_verified
    .AddInMemoryDataExtensionSchemas([
        BuiltInSchemas.UserProfile.Extend(department, employeeId, OidcStandardAttributes.EmailVerified)
    ]);
// Don't call AddProfileService<T>() as well. UM's profile service is already registered.

builder.Services.AddRazorPages();

var app = builder.Build();

using (var scope = app.Services.CreateScope())
{
    var schema = await scope.ServiceProvider.GetRequiredService<IStorageInstanceSchemaFactory>()
        .GetStorageInstanceSchema(CancellationToken.None);
    await schema.MigrateAsync(CancellationToken.None);
}

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();   // not UseAuthentication()
app.UseAuthorization();
app.MapUserManagement();
app.MapRazorPages();
app.Run();

public static class Config
{
    public static IEnumerable<IdentityResource> IdentityResources =>
    [
        new IdentityResources.OpenId(),
        new IdentityResources.Profile(),
        new IdentityResources.Email(),     // email, email_verified
        new IdentityResource("employee", "Employee info", ["department", "employee_id"])
    ];

    public static IEnumerable<ApiScope> ApiScopes => [ new ApiScope("api1", "My API") ];

    public static IEnumerable<Client> Clients =>
    [
        new Client
        {
            ClientId = "web",
            ClientName = "Web App",
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            ClientSecrets = { new Secret("secret".Sha256()) },
            RedirectUris = { "https://localhost:5002/signin-oidc" },
            PostLogoutRedirectUris = { "https://localhost:5002/signout-callback-oidc" },
            AllowedScopes = { "openid", "profile", "email", "employee", "api1" },
            // Put the claims directly in the ID token instead of only the userinfo endpoint:
            AlwaysIncludeUserClaimsInIdToken = true
        }
    ];
}
```

## Setting values
```csharp
var update = profile.ToUpdate();
update.Set(AttributeCode.Create("department"), "Engineering");
update.Set(AttributeCode.Create("email_verified"), true);
await selfService.TryUpdateAsync(subjectId, update.Validate(), ct);
```

## Client side
Request `scope=openid profile email employee`. If you leave out `AlwaysIncludeUserClaimsInIdToken`, the OIDC handler needs `GetClaimsFromUserInfoEndpoint = true` and `ClaimActions.MapUniqueJsonKey("department", "department")`.

For claims in **access tokens**, add the claim types to an `ApiResource`/`ApiScope` `UserClaims`.
