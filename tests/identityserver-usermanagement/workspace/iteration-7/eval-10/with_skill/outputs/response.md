# SCIM provisioning from Okta / Entra ID into IdentityServer 8.1 User Management

IdentityServer 8.1 User Management includes an inbound **SCIM 2.0 service provider** (RFC 7643/7644; Advanced/Custom edition). Okta and Entra act as SCIM clients that create, update and deactivate users and groups through your `/scim` endpoints.

## Setup
```csharp
// SCIM requires userName, so start from the default SCIM user schema
var profileSchema = new SchemaConfiguration
{
    SchemaId = SchemaId.UserProfile,
    DisplayName = "User Profile",
    Groups = [.. DefaultScimUserSchema.Groups],
    AttributeDefinitions =
    [
        .. DefaultScimUserSchema.AttributeDefinitions,
        // scalar attributes so OIDC claims work (see "Claims" below)
        ScalarString("email"), ScalarString("given_name"), ScalarString("family_name")
    ]
};

builder.Services.AddIdentityServer(o =>
{
    o.UserInteraction.LoginUrl = "/Account/Login";
    o.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddStorage(s => s.AddPostgreSql())
    .AddInMemoryDataExtensionSchemas([profileSchema])
    .AddInMemoryApiResources([ScimResources.ApiResource])                                   // audience urn:duende:scim
    .AddInMemoryApiScopes([ScimResources.FullAccessScope, ScimResources.ReadOnlyScope])     // scim, scim.read
    .AddInMemoryClients([
        new Client
        {
            ClientId = "entra-scim",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret(builder.Configuration["Scim:EntraSecret"].Sha256()) },
            AllowedScopes = { "scim" }
        },
        new Client
        {
            ClientId = "okta-scim",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret(builder.Configuration["Scim:OktaSecret"].Sha256()) },
            AllowedScopes = { "scim" },
            AccessTokenLifetime = 60 * 60 * 24 * 90   // Okta stores a fixed bearer token
        }
    ])
    .AddUserManagement(users => users.EnableScim(o =>
    {
        o.MaxResults = 50;          // default/cap 200
        // MaxBulkOperations (100), MaxBulkPayloadSize (1 MB), CursorTimeout (1h)
    }));

// Cursors are protected with Data Protection, so share the key ring across instances
builder.Services.AddDataProtection().PersistKeysToDbContext<KeysDbContext>().SetApplicationName("idsrv");

var app = builder.Build();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapScim();       // requires EnableScim: /scim/Users, /Groups, /Bulk, /ServiceProviderConfig, /ResourceTypes, /Schemas
app.MapRazorPages();
app.Run();
```

## Authorization
- Data endpoints require a bearer token with audience `urn:duende:scim` and scope **`scim`** (read/write) or **`scim.read`** (read-only). `.search` counts as read, `/Bulk` as write.
- Provisioning clients use **client credentials**.
- **Entra ID**: does OAuth2 client credentials itself. Configure the token endpoint, client ID and secret in the enterprise app's provisioning settings. Tenant URL: `https://id.example.com/scim`.
- **Okta**: stores a **static bearer token**. Mint a long-lived token for `okta-scim`, paste it into the Okta app, and **rotate it** on a schedule.
- Leave `ScimOAuthOptions.Authority` unset to validate tokens in-process (against the current space). Change it with `ConfigureScimOAuth`. Custom policies go in `AuthorizationPolicyName`/`ReadAuthorizationPolicyName`/`WriteAuthorizationPolicyName`, and replace the built-in ones. You can, for example, also require a specific `client_id`.
- With path-based Spaces, call `UseSpaceResolution()` before routing/auth. A fixed `Authority` together with Spaces fails at startup for the built-in policies.

## Behavior to know
- SCIM `id` = the subject ID.
- `active` maps to the native user active state. An omitted `active` on PUT **reactivates** the user. Deactivation blocks sign-in, but sessions and grants have to be cleaned up separately.
- A user's `groups` attribute is read-only. Manage membership through `/Groups`. Group `externalId` is case-exact (`GroupConfiguration.ExternalId`).
- A valid `password` on create registers a password authenticator. Usually you'd rather federate or use passwordless.

## Claims: what to watch for
`UserManagementProfileService` only issues claims for **scalar** attributes. SCIM's `emails` (multi-valued complex) and `name` (complex) **won't** become `email`/`given_name`/`family_name` claims. So:
- Add scalar `email`, `given_name` and `family_name` attributes (as above), and
- map provider fields onto them:
  - **Entra**: attribute mappings `mail` → email, `givenName` → given_name, `surname` → family_name. Use custom extension attributes in the SCIM mapping.
  - **Okta**: add custom app-profile attributes and map them in the provisioning attribute mappings.
- Or write a custom `IProfileService` that flattens `emails[primary].value` and `name.givenName`/`familyName`.
- Add those claim types to your identity resources' `UserClaims`.
- Groups → roles/group claims: emit them deliberately (custom profile service or identity resource), and mind token size with large group counts.

## Operational tips
- **Don't auto-retry SCIM `POST`s.** A retry can create duplicates or conflicts.
- Logging category `Duende.UserManagement.Scim`. At Information/Trace it can log personal data, so set levels carefully.
- Test with each provider's validator (Entra SCIM validator, Okta Runscope/CRUD tests) first.
- Docs: https://docs.duendesoftware.com/identityserver/identity/user-management/scim/
