# Migrating ASP.NET Identity users to Duende User Management

There's **no built-in migration**. You write a one-time import: read the ASP.NET Identity tables directly, map each user to a `UserImportRecord`, and call `IUserImporter.ImportAsync`. Users keep access because you:

1. **Keep subject IDs** (`UserSubjectId.Create(user.Id)`), so `sub` claims, existing grants and data in downstream APIs still match.
2. **Import the existing password hashes as-is** and verify them with a custom `IPasswordHashAlgorithm`. On the first successful login, User Management re-hashes with its own algorithm (`NeedsRehash => true`).
3. Import email (and other attributes) so users can also use email OTP or enroll in passkeys/TOTP later.

## Registration
```csharp
builder.Services.AddDbContext<SourceIdentityDbContext>(o =>
    o.UseSqlServer(builder.Configuration.GetConnectionString("AspNetIdentity")));

builder.Services.AddIdentityServer()
    .AddStorage(s => s.AddPostgreSql())
    .AddUserManagement(users => users.Authentication(auth =>
        auth.AddPasswordHashAlgorithm<AspNetIdentityPasswordHashAlgorithm>()));

// Optional: overwrite existing records on re-runs (the default skips them)
// builder.Services.AddSingleton<IUserImportConflictResolver, OverwriteConflictResolver>();
builder.Services.AddHostedService<AspNetIdentityMigrationService>();

public class SourceIdentityDbContext(DbContextOptions<SourceIdentityDbContext> o)
    : IdentityDbContext<IdentityUser>(o);
```
Read the database with a minimal `IdentityDbContext`, not `UserManager`.

## Password hash algorithm (verify only)
```csharp
public sealed class AspNetIdentityPasswordHashAlgorithm : IPasswordHashAlgorithm
{
    public const string Id = "aspnet-identity";
    public string AlgorithmId => Id;
    public HashedPasswordData Hash(string password) => throw new NotSupportedException();

    public bool Verify(string password, HashedPasswordData data)
    {
        // Decode data.Parameters["blob"] (base64):
        //  0x00 => V2: PBKDF2-HMACSHA1, 1000 iterations, 16-byte salt, 32-byte subkey
        //  0x01 => V3: header with PRF, iteration count and salt length, then salt and subkey
        // Compare with CryptographicOperations.FixedTimeEquals.
        // Copy the full implementation from the Duende docs guide.
        ...
    }
    public bool NeedsRehash(HashedPasswordData data) => true;

    public static HashedPasswordData CreateImportData(string hash) =>
        new(Id, [], [], new Dictionary<string, string> { ["blob"] = hash });
}
```

## Import service
```csharp
public class AspNetIdentityMigrationService(IServiceProvider root, ILogger<AspNetIdentityMigrationService> logger) : IHostedService
{
    public async Task StartAsync(CancellationToken ct)
    {
        using var scope = root.CreateScope();
        var sp = scope.ServiceProvider;

        // The schema must exist first
        var schemaDb = await sp.GetRequiredService<IStorageInstanceSchemaFactory>().GetStorageInstanceSchema(ct);
        await schemaDb.MigrateAsync(ct);

        var sourceDb = sp.GetRequiredService<SourceIdentityDbContext>();
        var importer = sp.GetRequiredService<IUserImporter>();
        var schema = await sp.GetRequiredService<IUserProfileAdmin>().GetSchemaAsync(ct);
        var users = await sourceDb.Users.AsNoTracking().ToListAsync(ct);

        var records = users.Select(user =>
        {
            var attrs = new AttributeValueCollection(schema);
            var email = AttributeCode.Create("email");
            if (!string.IsNullOrEmpty(user.Email) && schema.AttributeDefinitions.ContainsKey(email))
                attrs.Set(email, user.Email);
            // Only set attributes the schema defines. Unknown attributes fail that record.

            return new UserImportRecord
            {
                SubjectId = UserSubjectId.Create(user.Id),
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
            var result = await importer.ImportAsync(records.Skip(i).Take(batchSize).ToList(), ct);
            foreach (var r in result.Results.Where(r => r.Status == UserImportStatus.Failed))
                logger.LogWarning("FAILED {SubjectId}: {Error}", r.SubjectId, r.Error);
        }
    }
    public Task StopAsync(CancellationToken ct) => Task.CompletedTask;
}
```

## What to watch for
- **Schema fit**: the built-in profile has `email` (required, unique), `name`, `given_name` and `family_name`. If users log in by username, extend or replace the schema with a `userName` attribute. Users with no email, or with duplicate emails (unique values are case-insensitive by default), will fail. Clean the data first.
- **Claims** from `AspNetUserClaims` map to profile attributes. Add them to the schema first. Complex attributes (`name`, `emails`, `phoneNumbers`, `addresses`) are dictionaries.
- **Roles**: create roles/groups first, then attach them with `MembershipImport`.
- **Other authenticators**: `AuthenticatorImport` also takes external logins (`AspNetUserLogins`, so federated users keep their links), TOTP (authenticator keys), recovery codes, OTP addresses and passkeys.
- **Idempotent**: each record imports independently, and existing users are skipped by default, so it's safe to re-run. Use `IUserImportConflictResolver` to overwrite.
- Try a small batch first and test logins (password, external). Then cut over, and invite users to enroll in passkeys or passwordless OTP.
- Freeze writes to the old store during cutover, or run a final delta import with an overwrite resolver.

Guide: https://docs.duendesoftware.com/identityserver/identity/user-management/import/aspnet-identity/
