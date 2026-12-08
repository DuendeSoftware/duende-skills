# Migrating from ASP.NET Identity to Duende User Management

Goal: users keep their identity (same `sub`) and credentials.

1. **Preserve subject IDs.** Import each `AspNetUsers.Id` as the user's subject ID so existing tokens, consents, persisted grants and downstream data still match.
2. **Import password hashes as-is.** ASP.NET Identity uses PBKDF2 (V3 format). Import the hash and configure User Management (or a custom password verifier) to verify the legacy format and rehash on next successful login. Don't force resets unless you must.
3. **Carry over profile data:** email, `EmailConfirmed`, phone, user claims (`AspNetUserClaims`), roles (`AspNetUserRoles`) → groups/roles.
4. **External logins** (`AspNetUserLogins`): map provider + key so Google/Microsoft users link to the same account.
5. **MFA:** TOTP authenticator keys (`AspNetUserTokens`) can be migrated; otherwise prompt re-enrollment.
6. **Lockout/security stamp:** migrate lockout state; security stamp invalidates old cookies — expect one re-login.

## Sample import job
```csharp
foreach (var u in await identityDb.Users.AsNoTracking().ToListAsync())
{
    await userStore.CreateAsync(new ImportedUser
    {
        SubjectId = u.Id,
        Email = u.Email,
        EmailVerified = u.EmailConfirmed,
        PasswordHash = u.PasswordHash,  // legacy format, rehash on login
        Claims = await GetClaims(u.Id),
    });
}
```

## Rollout
- Run in a test env, verify logins for sample accounts.
- Freeze writes (or dual-write) during cutover, run delta import.
- Alternative: lazy migration — on login, if user is not found, validate against the old Identity DB and create the user then.
- Keep the old DB read-only for rollback.
