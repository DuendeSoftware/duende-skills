---
name: identityserver-usermanagement
description: "Setting up Duende User Management with IdentityServer: passwordless authentication (OTP, TOTP, passkeys), storage configuration, user lifecycle, and migration from ASP.NET Identity."
invocable: false
---

# User Management

## When to Use This Skill

- Adding user management to a Duende IdentityServer project
- Setting up passwordless authentication (OTP, TOTP, passkeys)
- Configuring storage providers (PostgreSQL, SQL Server, SQLite)
- Integrating User Management with IdentityServer for claims and login/logout
- Managing user profiles, roles, and groups
- Migrating users from ASP.NET Identity

## Core Principles

- Duende User Management is **passwordless-first** — OTP email/SMS is the default flow
- Requires .NET 10. With IdentityServer 8.1+, User Management is included in `Duende.IdentityServer` (no extra package); on 8.0 add `Duende.UserManagement.IdentityServer8`
- Storage is **document-based** (no EF migrations) but the schema is **not** auto-created — call `IStorageInstanceSchema.MigrateAsync()` at startup or as a deployment step
- Select the storage provider with `AddStorage(...)` on the IdentityServer builder, not inside `AddUserManagement()`; OTP/authentication options go inside `AddUserManagement(options => options.Authentication(...))`
- Use `app.UseIdentityServer()` (not `UseAuthentication()` separately)

Docs (User Management, IdentityServer 8.x):
- Overview: https://docs.duendesoftware.com/identityserver/identity/user-management/
- Getting started: https://docs.duendesoftware.com/identityserver/identity/user-management/getting-started/
- IdentityServer integration: https://docs.duendesoftware.com/identityserver/identity/user-management/identityserver-integration/
- Authentication: https://docs.duendesoftware.com/identityserver/identity/user-management/authentication/overview/ (OTP `authentication/otp/`, passkeys `authentication/passkeys/`, TOTP `authentication/totp/`)
- Profiles / roles & groups / lifecycle: https://docs.duendesoftware.com/identityserver/identity/user-management/fundamentals/profiles/, `fundamentals/roles-and-groups/`, `fundamentals/user-lifecycle/`
- Configuration reference: https://docs.duendesoftware.com/identityserver/identity/user-management/reference/configuration/ ; SMTP sender: https://docs.duendesoftware.com/identityserver/identity/user-management/reference/smtp-otp-sender/

## Setup

### 1. Add Packages

```bash
dotnet add package Duende.IdentityServer
# IdentityServer 8.0 only (8.1+ includes User Management in Duende.IdentityServer):
dotnet add package Duende.UserManagement.IdentityServer8
dotnet add package Duende.Storage.Sqlite  # or Duende.Storage.PostgreSql, Duende.Storage.MsSql, Duende.Storage.Oracle (8.1+)
```

### 2. Configure Program.cs

```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    // Storage: select a Duende Storage provider on the IdentityServer builder
    .AddStorage(storage => storage.AddSqlite(o => o.ConnectionString = "Data Source=users.db"))
    // .AddStorage(storage => storage.AddPostgreSql())   // needs an NpgsqlDataSource registered in DI
    // .AddStorage(storage => storage.AddMsSql(o => { })) // needs a CreateSqlConnection registered in DI
    .AddUserManagement(options =>
    {
        // OTP delivery
        options.Authentication(auth => auth.UseSmtpOtpDispatcher(smtp =>
            builder.Configuration.GetSection("Smtp").Bind(smtp)));
    });

builder.Services.AddRazorPages();

var app = builder.Build();

// Create/upgrade the database schema (development convenience; use a deployment step in production)
using (var scope = app.Services.CreateScope())
{
    var schemaFactory = scope.ServiceProvider.GetRequiredService<IStorageInstanceSchemaFactory>();
    var schema = await schemaFactory.GetStorageInstanceSchema(CancellationToken.None);
    await schema.MigrateAsync(CancellationToken.None);
}

app.UseIdentityServer();
app.MapRazorPages();
app.Run();
```

### 3. OTP Dispatcher

**Console (development):** User Management ships no console dispatcher; implement `IOtpDispatcher` yourself:
```csharp
using Duende.UserManagement.Authentication.Otp;

public class ConsoleOtpDispatcher : IOtpDispatcher
{
    public bool CanDispatch(OtpAddress address) => true;

    public Task DispatchAsync(OtpAddress address, PlainTextOtp otp, TimeSpan expiresAfter, CancellationToken ct)
    {
        Console.WriteLine($"OTP for {address}: {otp.Text}");
        return Task.CompletedTask;
    }
}

builder.Services.AddSingleton<IOtpDispatcher, ConsoleOtpDispatcher>();
```

**SMTP (production):**
```csharp
.AddUserManagement(options => options.Authentication(auth => auth.UseSmtpOtpDispatcher(x =>
{
    x.Host = "smtp.example.com";       // required
    x.Port = 587;                      // default 1025
    x.EnableSsl = true;                // default true
    x.FromEmail = "noreply@example.com"; // required
    x.FromName = "MyApp";              // required
    // optional: Domain, PlainTextTemplate, HtmlTemplate, SubjectTemplate (see SMTP sender reference)
})));
```

## Authentication Methods

| Method | Description | Setup |
|--------|-------------|-------|
| **OTP** (default) | One-time codes via email/SMS | `IOtpDispatcher` implementation |
| **TOTP** | Authenticator apps (RFC 6238) | Built-in, user enrollment required |
| **Passkeys** | WebAuthn/FIDO2 phishing-resistant | Built-in, browser support required |
| **Passwords** | Traditional username/password (PBKDF2) | Opt-in, not recommended as primary |
| **External** | OAuth 2.0 / OIDC federated login | Standard ASP.NET Core auth handlers |
| **Recovery codes** | Single-use backup codes | Auto-generated during 2FA setup |

## IdentityServer Integration

`AddUserManagement()` is called on the IdentityServer builder — it automatically:
- Registers `IProfileService` for claims delivery
- Handles login/logout flows
- Maps user attributes to identity token claims

### Claims Mapping

User profile attributes are mapped to claims based on requested scopes:
- `openid` → `sub`
- `profile` → `name`, `given_name`, `family_name`, etc.
- `email` → `email` (`email_verified` is **not** in the built-in profile schema; add it with `BuiltInSchemas.UserProfile.Extend(OidcStandardAttributes.EmailVerified)` and set it, e.g. `attributes.Set(AttributeCode.Create("email_verified"), true)`)

Custom attributes are available through custom identity resources.

## Storage

User Management uses the **Duende Storage** layer (document-based, in a relational DB). Storage is selected with `AddStorage(...)` on the IdentityServer builder, **not** inside `AddUserManagement`. `AddUserManagement(...)` only maps the `user-management` data category to a storage instance.

| Provider | Package | Registration |
|----------|---------|--------------|
| SQLite | `Duende.Storage.Sqlite` | `storage.AddSqlite(o => o.ConnectionString = "...")`; `AddSqliteInMemory()` for tests only |
| PostgreSQL (recommended for production, native JSONB) | `Duende.Storage.PostgreSql` | `storage.AddPostgreSql()` with an `NpgsqlDataSource` singleton in DI; `SchemaName` option |
| SQL Server | `Duende.Storage.MsSql` | `storage.AddMsSql(o => { })` with a `CreateSqlConnection` singleton in DI |
| Oracle (8.1+) | `Duende.Storage.Oracle` | production database; see Duende Storage Oracle docs |

In 8.1 production-grade databases are SQL Server, PostgreSQL and Oracle; SQLite is for development/tests. Calling `MigrateAsync()` at startup is a dev convenience; in production run migrations as a single deployment step (e.g. the Duende CLI `storage migrate`), never concurrently with startup migration. On 8.0 the provider is registered inside `AddUserManagement` (`um.AddPostgreSqlStore()`, `AddMsSqlStore`, `AddSqliteStore`, `AddSqliteInMemoryStore`) and migrated via `IDatabaseSchema.MigrateAsync`. Docs: https://docs.duendesoftware.com/identityserver/identity/user-management/fundamentals/storage/

- No EF Core migrations, but the common storage schema must be created: `IStorageInstanceSchema.MigrateAsync` (from `IStorageInstanceSchemaFactory.GetStorageInstanceSchema(ct)`). It's idempotent (advisory locks on PostgreSQL). In production run it as a separate deployment step. `CheckVersionAsync` returns `IsCompatible`/`CurrentVersion`/`RequiredVersion` for a startup compatibility check.
- **Shared instance**: if `AddStorage(...)` already registered a provider for the default instance (with `AddConfigurationStorage()`/`AddOperationalStorage()`), call `AddUserManagement(...)` **without** registering the provider again; IdentityServer and User Management share the DB and schema (different entity types). Selecting a second provider for the same instance throws `InvalidOperationException`.
- **Dedicated database**: `var umInstance = StorageInstanceId.Create("user-management");` + `.AddStorage(umInstance, storage => storage.AddPostgreSql(sp => sp.GetRequiredKeyedService<NpgsqlDataSource>(umInstance.Value)))` + `.AddUserManagement(umInstance, um => { })`. Migrate that instance explicitly: `GetStorageInstanceSchema(umInstance, ct)`.
- This page's storage covers only User Management data (profiles, authenticators, roles, groups); IdentityServer config/operational data uses whichever provider you chose (EF Core, Duende Storage, ...). See `identityserver-duende-storage`.
- With **Spaces**, User Management data is stored in the resolved space's pool by default (isolated users per space); see `identityserver-spaces`.

## Profile Schema

Profile attributes are defined by a schema (`SchemaConfiguration`, `SchemaId.UserProfile`). `AddUserManagement(...)` registers `BuiltInSchemas.UserProfile` (email [unique, required], name, given_name, family_name; each access returns a new mutable instance). With defaults, users register and log in by `email`.

```csharp
// Extend (throws InvalidOperationException if an attribute/group code already exists)
var department = new AttributeDefinition
{
    Code = AttributeCode.Create("department"),
    AttributeType = new ScalarAttributeType(ScalarDataType.String),
    Description = AttributeDescription.Create("The department the user belongs to.")
};
builder.Services.AddIdentityServer()
    .AddUserManagement(_ => { })
    .AddInMemoryDataExtensionSchemas([BuiltInSchemas.UserProfile.Extend(department)]);
```

- Attribute definitions have `ScalarAttributeType.Casing` (`AttributeCasing.Insensitive` default, or `Sensitive`; only String attributes may be Sensitive). Unique values follow casing (8.1: `Alice` and `alice` collide for Insensitive); upgrading from UM 1.0 requires the storage migrations (schema V004) and re-indexing unique attributes. 8.1 validates nested properties/list elements on save and omits non-conforming stored values on read.
- `Extend(attributes, groups)` also adds `AttributeGroup`s; attributes get `GroupCode`/`Order` (not unique; apply a secondary sort). There is no dedicated reorder API: build/replace the schema.
- **Replace**: register a full `SchemaConfiguration` with `SchemaId.UserProfile` (e.g. login by a custom `username` attribute); none of the built-in attributes remain unless re-added. A schema with the same `SchemaId` as the built-in always wins; registration order relative to `AddUserManagement` doesn't matter; the last registered wins.
- **Runtime editing**: `AddDynamicSchemas()` gives you `ISchemaAdmin` (get-modify-`UpdateAsync` with the version for optimistic concurrency). In that mode in-memory schemas (including the built-in profile) are **not used or seeded**; `GetAsync(SchemaId.UserProfile)` returns not-found until you create it.
- `OidcStandardAttributes.*` (e.g. `MiddleName`, `Nickname`) can be passed to `Extend`; `Email`/`Name`/`GivenName`/`FamilyName` are already included.
- Removing an attribute from the schema does not purge stored values (validated on write only). `IUserProfileSchemaAdmin` was removed; use `ISchemaAdmin`.
- `profile.ToUpdate()` returns a mutable `AttributeValueCollection` for read-modify-write with `IUserProfileSelfService.TryUpdateAsync(subjectId, update.Validate(), ct)`.
- 8.1 role/group types: `CreateRole`/`UpdateRole`/`RoleConfiguration` and `CreateGroup`/`UpdateGroup`/`GroupConfiguration` (adds `ExternalId`) replace the 8.0 `Role`/`Group` records; `GroupFilter.SearchExpression` is gone. See https://docs.duendesoftware.com/identityserver/identity/user-management/fundamentals/roles-and-groups/
- Membership is managed through the single `IMembershipAdmin` (replaces `IRoleMembershipAdmin`/`IGroupMembershipAdmin`) alongside `IRoleAdmin`/`IGroupAdmin`.

## Passkeys

`AddUserManagement(...)` registers the passkey services automatically (ES/RS/PS signature algorithms, WebAuthn ceremonies, credential storage, challenge management). Passkey endpoints (incl. `/passkeys/js`) require `app.MapUserManagement()`. `ChallengeSize` defaults to 32 bytes (min 16; smaller fails startup validation; set `options.Passkeys.ChallengeSize = 64` inside `auth.Configure(...)`). 8.1 adds `ISignatureVerifier` + `auth.AddPasskeySignatureVerifier<T>()` for extra COSE algorithms (exactly one verifier per algorithm; duplicates fail at startup). Stored `Transports` are client-reported hints, not verified. Passkeys can also be a second factor. Docs: https://docs.duendesoftware.com/identityserver/identity/user-management/authentication/passkeys/

## User Lifecycle

- **Creation**: Users are created on first authentication (passwordless) or via admin APIs
- **Profiles**: Custom attributes stored as key-value pairs, organized in attribute groups
- **Roles & Groups**: RBAC support with group membership and role inheritance
- **Deletion**: Full user deletion with cascade
- **Deactivation (8.1)**: `IUserAdmin.TrySetIsActiveAsync/TryGetIsActiveAsync`. Inactive users can't sign in with any authenticator and `UserManagementProfileService.IsActiveAsync` reports inactive (refresh tokens refused). Deactivation does NOT end sessions or revoke grants, and reactivating makes unexpired refresh tokens work again; for permanent deactivation also remove grants (`IPersistedGrantService.RemoveAllGrantsAsync`) and end sessions.

## SCIM Provisioning (8.1+)

User Management includes an inbound SCIM 2.0 service provider (RFC 7643/7644; Advanced/Custom edition; experimental with `duende_experimental` diagnostic in UM 1.0/IS 8.0). Provisioning clients (Entra ID, Okta, HR systems) call your IdentityServer to create/update/delete users and groups.

```csharp
// Profile schema must define userName (SCIM requires it): use DefaultScimUserSchema
var profileSchema = new SchemaConfiguration
{
    SchemaId = SchemaId.UserProfile, DisplayName = "User Profile",
    Groups = [.. DefaultScimUserSchema.Groups],
    AttributeDefinitions = [.. DefaultScimUserSchema.AttributeDefinitions]
};
identityServer.AddInMemoryDataExtensionSchemas([profileSchema])
    .AddInMemoryApiResources([ScimResources.ApiResource])
    .AddInMemoryApiScopes([ScimResources.FullAccessScope, ScimResources.ReadOnlyScope])  // scim, scim.read
    .AddUserManagement(users => users.EnableScim(o => { o.MaxResults = 50; }));
app.MapScim();   // requires EnableScim; endpoints under /scim (Users, Groups, Bulk, ServiceProviderConfig, ResourceTypes, Schemas)
```

- Routes are configurable via `ScimEndpointOptions` (2nd arg of `EnableScim`); limits via `ScimOptions` (`MaxResults` default/cap 200, `MaxBulkOperations` 100, `MaxBulkPayloadSize` 1 MB, `CursorTimeout` 1h; full list in the SCIM docs).
- Data endpoints require a bearer token for audience `urn:duende:scim` with scope `scim` (read/write) or `scim.read`; clients use `client_credentials`. Leave `ScimOAuthOptions.Authority` unset to validate in-process against the current space; configure via `ConfigureScimOAuth`. Custom policies via `AuthorizationPolicyName`/`ReadAuthorizationPolicyName`/`WriteAuthorizationPolicyName` replace the built-in ones (`.search` = read, `/Bulk` = write). Path-based Spaces need `UseSpaceResolution()` before routing/auth; fixed `Authority` with Spaces fails startup for built-in policies.
- SCIM `id` = subject id; `active` maps to the native user active state (omitted `active` on PUT reactivates); user `groups` is read-only; group `externalId` is case-exact (`GroupConfiguration.ExternalId`); a valid `password` on create registers a password authenticator.
- Claims: `UserManagementProfileService` only issues claims for **scalar** attributes, so complex SCIM `emails`/`name` are not issued as `email`/`given_name`; add scalar `email`, `given_name`, `family_name` attributes and map provider fields (Entra: `mail`/`givenName`/`surname`; Okta: custom app-profile attributes) or use a custom `IProfileService`.
- Okta stores a fixed bearer token (set a long access-token lifetime and rotate it); Entra uses OAuth2 client credentials itself. Cursors use Data Protection: share the key ring across instances. Don't auto-retry SCIM `POST`s. Logging category `Duende.UserManagement.Scim` (can contain personal data at Information/Trace).
- Docs: https://docs.duendesoftware.com/identityserver/identity/user-management/scim/ (8.1+)

## Migration from ASP.NET Identity

There is no built-in migration option. Read the source ASP.NET Identity database directly (a minimal `IdentityDbContext<IdentityUser>`, not `UserManager`), map each user to a `UserImportRecord`, and call `IUserImporter.ImportAsync` (registered automatically; typically from a hosted service run once on startup, after `MigrateAsync()`).

```csharp
// 1. Register a custom IPasswordHashAlgorithm that verifies the raw ASP.NET Identity hash
builder.Services.AddIdentityServer()
    .AddUserManagement(users => users.Authentication(auth =>
        auth.AddPasswordHashAlgorithm<AspNetIdentityPasswordHashAlgorithm>()));

// 2. Optional: overwrite on re-runs (default resolver skips existing records, retries on concurrency conflicts)
builder.Services.AddSingleton<IUserImportConflictResolver, OverwriteConflictResolver>();
builder.Services.AddHostedService<AspNetIdentityMigrationService>();
```

```csharp
// Hash algorithm (verify-only). Illustrative: Verify is abbreviated; copy the full V2/V3 PBKDF2 implementation from
// https://docs.duendesoftware.com/identityserver/identity/user-management/import/aspnet-identity/
public sealed class AspNetIdentityPasswordHashAlgorithm : IPasswordHashAlgorithm
{
    public const string Id = "aspnet-identity";
    public string AlgorithmId => Id;
    public HashedPasswordData Hash(string password) => throw new NotSupportedException();
    public bool Verify(string password, HashedPasswordData data) =>
        throw new NotImplementedException("See docs: decode base64 blob; 0x00 = V2 PBKDF2-SHA1, 0x01 = V3 (PRF/iterations/salt header)");
    public bool NeedsRehash(HashedPasswordData data) => true; // rehash on first successful login
    public static HashedPasswordData CreateImportData(string aspNetPasswordHash) =>
        new(Id, [], [], new Dictionary<string, string> { ["blob"] = aspNetPasswordHash });
}

// Inside the hosted service's StartAsync (using a scope `sp`)
var sourceDb = sp.GetRequiredService<SourceIdentityDbContext>();   // IdentityDbContext<IdentityUser>
var importer = sp.GetRequiredService<IUserImporter>();
var schema = await sp.GetRequiredService<IUserProfileAdmin>().GetSchemaAsync(ct);
var users = await sourceDb.Users.AsNoTracking().ToListAsync(ct);

var records = users.Select(user =>
{
    var attrs = new AttributeValueCollection(schema);
    // Only set attributes the schema defines, otherwise the import of that record fails
    var emailCode = AttributeCode.Create("email");
    if (!string.IsNullOrEmpty(user.Email) && schema.AttributeDefinitions.ContainsKey(emailCode))
        attrs.Set(emailCode, user.Email);
    var userNameCode = AttributeCode.Create("userName");   // custom/SCIM-style schema only
    if (!string.IsNullOrEmpty(user.UserName) && schema.AttributeDefinitions.ContainsKey(userNameCode))
        attrs.Set(userNameCode, user.UserName);

    return new UserImportRecord
    {
        SubjectId = UserSubjectId.Create(user.Id),       // preserve existing subject ids
        ProfileAttributes = attrs.Validate(),
        Authenticators = new AuthenticatorImport
        {
            Password = string.IsNullOrEmpty(user.PasswordHash) ? null
                : new PasswordImport(AspNetIdentityPasswordHashAlgorithm.CreateImportData(user.PasswordHash))
        }
    };
}).ToList();

const int batchSize = 100;
for (var i = 0; i < records.Count; i += batchSize)
{
    var batch = records.Skip(i).Take(batchSize).ToList();
    UserImportBatchResult result = await importer.ImportAsync(batch, ct);
    foreach (var r in result.Results.Where(r => r.Status == UserImportStatus.Failed))
        logger.LogWarning("FAILED {SubjectId}: {Error}", r.SubjectId, r.Error);
}
```

Key points:
- Each record is imported independently; one failure doesn't affect others. Import is idempotent for new users (existing records are skipped by default); register an `IUserImportConflictResolver` to overwrite.
- Passwords: store the original hash as-is via `PasswordImport(HashedPasswordData)`; the custom `IPasswordHashAlgorithm` verifies it and User Management re-hashes with its preferred algorithm on the first successful login.
- Claims from `AspNetUserClaims` map to profile attributes; `name`, `emails`, `phoneNumbers`, `addresses` are complex attributes (dictionaries), and attributes missing from the schema cause import failure, so guard with `schema.AttributeDefinitions.ContainsKey(...)`.
- `AuthenticatorImport` also supports OTP addresses, passkeys, TOTP, external and recovery codes; `MembershipImport` (groups/roles must already exist). See import reference.
- After migration, users can enroll in passwordless methods. Test with a small batch first.
- Full guide: https://docs.duendesoftware.com/identityserver/identity/user-management/import/aspnet-identity/ ; import reference: https://docs.duendesoftware.com/identityserver/identity/user-management/import/reference/

## Common Anti-Patterns

❌ Putting storage config inside `AddUserManagement()` — select the provider with `.AddStorage(...)` on the IdentityServer builder
❌ Using `UseAuthentication()` instead of `UseIdentityServer()` — IdentityServer middleware handles auth
❌ Skipping `IStorageInstanceSchema.MigrateAsync()` — database tables won't exist on first run
❌ Calling `AddStorage(...)` again for the same instance when IdentityServer already registered it — throws
❌ Using in-memory storage in production — data is lost on restart

## Common Pitfalls

1. **Storage configuration location**: storage is selected with `AddStorage(storage => storage.AddSqlite(...))` on the IdentityServer builder; `AddUserManagement(...)` maps its data to the (default or a named) storage instance.
2. **.NET 10 required**: User Management requires .NET 10 SDK or later.
3. **OTP dispatcher required**: Without an `IOtpDispatcher`, the default OTP flow cannot send codes. Implement and register your own `IOtpDispatcher` (e.g. a console one) for development.
4. **LoginUrl/LogoutUrl**: Must be set in IdentityServer options to point to your account pages.
5. **Schema creation**: Run `IStorageInstanceSchema.MigrateAsync()` (per instance) before the app handles requests; in production prefer a deployment step.

## Related Skills

- `identityserver-duende-storage` — Duende Storage provider, instances and schemas
- `identityserver-spaces` — per-space user isolation
- `identityserver-configuration` — IdentityServer host configuration and options
- `identityserver-ui-flows` — Login/logout UI flows
- `identityserver-saml` / `identityserver-sessions-providers` — other IdentityServer 8 areas
- `identityserver-upgrade-v7-to-v8` — Migration guide for v8 (includes User Management as new feature)
- `aspnetcore-authentication` — ASP.NET Core authentication fundamentals
