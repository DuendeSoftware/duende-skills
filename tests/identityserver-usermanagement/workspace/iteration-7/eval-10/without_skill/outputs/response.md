# SCIM provisioning from Okta/Entra into IdentityServer 8.1 User Management

## Setup
Enable the SCIM 2.0 endpoints and protect them:
```csharp
builder.Services.AddIdentityServer()
    .AddUserManagement(um => um.Scim.Enabled = true)
    .AddPostgreSqlStore(cs);

builder.Services.AddAuthentication()
    .AddJwtBearer("scim", o =>
    {
        o.Authority = "https://login.example.com";
        o.Audience = "scim";
    });
builder.Services.AddAuthorization(o =>
    o.AddPolicy("scim", p => p.AddAuthenticationSchemes("scim")
        .RequireAuthenticatedUser().RequireClaim("scope", "scim")));

app.MapScim("/scim/v2").RequireAuthorization("scim");
```

## Authorization
- Okta/Entra send a bearer token. Either issue a long-lived token for a dedicated client (client credentials, `scim` scope) and paste it in the IdP provisioning config, or use a static secret token stored hashed. Entra supports a "Secret Token"; Okta supports bearer token or OAuth.
- Use a dedicated client per directory, rotate tokens, restrict by IP if possible, HTTPS only.

## IdP config
- Tenant URL: `https://login.example.com/scim/v2`
- Map attributes: `userName` → email/UPN, `externalId` → Entra objectId / Okta id, `name.givenName`, `name.familyName`, `emails[primary]`, `active`, groups.
- Test with "Provision on demand" (Entra) before enabling full sync.

## Claims pitfalls
- **Stable identity:** use `externalId`/the internal ID as `sub`, never email/UPN (they change).
- **`active=false`** is how deprovisioning arrives (Entra soft-deletes); make sure disabled users fail `IsActiveAsync` so tokens stop.
- **Groups:** group membership becomes claims; large groups can bloat tokens — emit only relevant groups or use roles, and use group IDs vs names consistently (names can be renamed).
- **Attribute mapping** differences: Entra uses enterprise extension (`urn:ietf:params:scim:schemas:extension:enterprise:2.0:User` for department/manager). Map these to your profile schema and to claim types explicitly.
- Claims update only when tokens are reissued; existing tokens keep stale claims until expiry.
- Avoid duplicate accounts if users already exist (match on email/externalId before creating).
- Entra sends PATCH ops with odd casing/value formats; test thoroughly.
