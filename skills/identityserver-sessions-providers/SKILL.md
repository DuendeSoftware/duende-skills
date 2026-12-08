---
name: identityserver-sessions-providers
description: "Guide for configuring server-side sessions, session management and querying, inactivity timeout, dynamic identity providers, and CIBA (Client Initiated Backchannel Authentication) in Duende IdentityServer."
invocable: false
---

# IdentityServer Sessions, Dynamic Providers, and CIBA

## When to Use This Skill

- Enabling and configuring server-side sessions for authentication state management
- Implementing session querying, revocation, and administrative tooling via `ISessionManagementService`
- Configuring inactivity timeout across IdentityServer and client applications
- Setting up the Entity Framework Core session store or implementing a custom `IServerSideSessionStore`
- Adding dynamic identity providers loaded from a database at runtime
- Implementing custom non-OIDC dynamic provider types (Google, SAML, etc.)
- Building a CIBA (Client Initiated Backchannel Authentication) flow
- Understanding edition requirements (Standard/Advanced; legacy Business/Enterprise) for these features

Docs (IdentityServer 8.x): https://docs.duendesoftware.com/identityserver/ui/server-side-sessions/ · `session-management/` · `session-expiration/` · `inactivity-timeout/` · `session-lifetime-recipes/` · dynamic providers: https://docs.duendesoftware.com/identityserver/ui/login/dynamicproviders/ · CIBA: https://docs.duendesoftware.com/identityserver/ui/ciba/

## Server-Side Sessions

### Why

The default self-contained cookie grows with tracked clients, can't be queried or revoked server-side, and can't coordinate inactivity. Server-side sessions keep the ticket on the server and only a reference in the cookie.

### Edition Requirements

Server-side sessions are part of the **Duende IdentityServer Standard, Advanced and Custom Edition** (and legacy Business and Enterprise).

### Enabling Server-Side Sessions

```csharp
// Program.cs
builder.Services.AddIdentityServer()
    .AddServerSideSessions();
```

**Important**: This call must come after any custom `IRefreshTokenService` implementation registration. Order matters in the ASP.NET Core service provider.

By default, sessions are stored in-memory. For production, use Entity Framework Core or a custom store.

### Using Entity Framework Core Store

```csharp
// Program.cs
builder.Services.AddIdentityServer()
    .AddServerSideSessions()
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = builder =>
            builder.UseSqlServer(connectionString,
                sql => sql.MigrationsAssembly(migrationsAssembly));
    });
```

The EF Core implementation is included in the operational store and supports the `IServerSideSessionStore` interface automatically. Duende Storage (`AddOperationalStorage()`) is also a supported store (see `identityserver-duende-storage`).

### Concurrent Session Updates (8.1)

8.1 uses optimistic concurrency on sessions: `IServerSideSessionStore.UpdateSessionAsync` now returns `Task<bool>` (`false` when the `Version` changed or the session was removed; stale update not written; `Version` 0 disables the check). The EF operational store needs a migration adding `Version` to `ServerSideSessions` (without it reads/deletes fail and new sign-ins don't persist a session) and 8.1 means **no rolling upgrade**: stop and upgrade all instances together. Custom stores must compare-and-increment the version atomically. A rejected ticket renewal that only moves issue/expiry times is skipped (debug log); other changes throw. A token call that loses an extension race still succeeds.

### Session Overwrite and Orphaned Grants

When a session key is reused by a different user/session, IdentityServer revokes the previous session's refresh tokens, reference tokens, auth codes and CIBA requests. In 8.1 only grants of clients with coordinated lifetime (`CoordinateLifetimeWithUserSession` or the global option) are revoked (plus grants of clients that no longer exist); others, e.g. `offline_access` clients with coordination off, survive. Customize with `ISessionReplacementService` (replacement is not a logout, so back-channel logout isn't involved).

### Custom Session Store

Implement `IServerSideSessionStore` and register it:

```csharp
// Program.cs — two-step registration
builder.Services.AddIdentityServer()
    .AddServerSideSessions()
    .AddServerSideSessionStore<YourCustomStore>();

// Or one-step registration
builder.Services.AddIdentityServer()
    .AddServerSideSessions<YourCustomStore>();
```

### Data Stored Server-Side

The session stores the serialized ASP.NET Core `AuthenticationTicket` (all claims + `AuthenticationProperties.Items`). The data is protected using ASP.NET Core's Data Protection API.

Queryable indices extracted from the session:

| Index        | Source                                            |
| ------------ | ------------------------------------------------- |
| Subject ID   | `sub` claim value                                 |
| Session ID   | `sid` claim value                                 |
| Display Name | Configurable claim type (e.g., `name` or `email`) |

Configure the display name claim. **Note**: `UserDisplayNameClaimType` is **unset (null) by default** due to PII concerns. You must explicitly set it if you want display names stored in the session index:

```csharp
// Program.cs
builder.Services.AddIdentityServer(options => {
    options.ServerSideSessions.UserDisplayNameClaimType = "name";
}).AddServerSideSessions();
```

## Session Management with ISessionManagementService

### Querying Sessions

```csharp
var userSessions = await _sessionManagementService.QuerySessionsAsync(new SessionQuery
{
    CountRequested = 10,
    SubjectId = "12345",
    DisplayName = "Bob",
});
```

### Paging Through Results

```csharp
// First page
var userSessions = await _sessionManagementService.QuerySessionsAsync(new SessionQuery
{
    CountRequested = 10,
});

// Next page
userSessions = await _sessionManagementService.QuerySessionsAsync(new SessionQuery
{
    ResultsToken = userSessions.ResultsToken,
    CountRequested = 10,
});
// Previous page: same ResultsToken with RequestPriorResults = true
```

### Performance Note on Querying

When listing sessions, prefer `GetSessionsAsync` over `QuerySessionsAsync`. The `QuerySessionsAsync` method performs a full-text search and may be slower. Use `QuerySessionsAsync` only when advanced filtering is needed.

### Terminating Sessions

Terminate sessions and optionally revoke tokens, consents, and send back-channel logout notifications:

```csharp
// Revoke everything for a user
await _sessionManagementService.RemoveSessionsAsync(new RemoveSessionsContext
{
    SubjectId = "12345"
});
```

Selective revocation (filtering by `SessionId` or `ClientIds` is also supported):

```csharp
// Only revoke refresh tokens, keep session and consents
await _sessionManagementService.RemoveSessionsAsync(new RemoveSessionsContext
{
    SubjectId = "12345",
    SessionId = "abc123",        // optional: target a specific session
    ClientIds = { "my_app" },    // optional: target specific clients
    RevokeTokens = true,
    RemoveServerSideSession = false,
    RevokeConsents = false,
    SendBackchannelLogoutNotification = false,
});
```

### `id_token_hint` shape checks (8.0.11+)

The end session endpoint ignores (not rejects) an `id_token_hint` that doesn't look like an identity token: it must have `sub`; its `typ` header (if present) must be in `IdentityServerOptions.IdentityTokenJwtTypes` (default only `JWT`); with missing/`JWT` typ it must not look like a logout token (`events` claim) or access token (`client_id` + `scope`). An ignored hint loses client-specific behavior (skipping the sign-out prompt, `post_logout_redirect_uri` validation context). If you issue identity tokens with another `typ`, add it to `IdentityTokenJwtTypes`.

### What RemoveSessionsAsync Cleans Up

`RemoveServerSideSession`, `RevokeTokens` (refresh + reference access tokens), `RevokeConsents` and `SendBackchannelLogoutNotification` (to clients with `BackChannelLogoutUri`) all default to **true**; set any to false to skip that step. Reference: https://docs.duendesoftware.com/identityserver/ui/server-side-sessions/session-management/

### What Logout Does and Doesn't Clean Up

`SignOutAsync` removes the IdentityServer cookie (and the server-side session record when enabled). By default it does **not** sign out of the external IdP, notify clients, or revoke tokens:

| Artifact | Default at logout | How to clean up |
| -------- | ----------------- | --------------- |
| IdentityServer cookie | Removed by `SignOutAsync` | - |
| Server-side session record | Removed automatically when enabled | - |
| External IdP session | Not signed out | External logout flow |
| Client app sessions | Not cleaned unless notified | Front/back-channel notification |
| Refresh tokens & reference access tokens | Kept | `CoordinateLifetimeWithUserSession` on the client, or global `Authentication.CoordinateClientLifetimesWithUserSession` (a client's own value wins; no server-side sessions required) |
| JWT access tokens | Never revoked, expire on their own | Keep lifetime short |
| Consents / other grants | Kept | `ISessionManagementService` / `IPersistedGrantService` (coordination does not revoke consents) |
| BFF session + refresh token | Refresh token revoked by default on BFF logout | - |

When a server-side session **expires** (no explicit logout), clients with a coordinated lifetime have tokens revoked and get a back-channel logout; other clients are only notified when `ExpiredSessionsTriggerBackchannelLogout = true` (default `false`). `ISessionManagementService.RemoveSessionsAsync` (admin-initiated termination) removes the session, sends back-channel logout, revokes tokens and consents by default; each step can be turned off.

## Server-Side Session Custom Metadata

Store per-sign-in metadata (device name, auth method, region) in the `AuthenticationTicket`'s `AuthenticationProperties.Items`. It stays inside IdentityServer and is **NOT** issued as claims.

### Writing Metadata

```csharp
var properties = new AuthenticationProperties();
properties.Items["device_name"] = "Bob's iPhone";
properties.Items["region"] = "eu-west";

await HttpContext.SignInAsync(identityServerUser, properties);
```

With ASP.NET Identity, pass `properties` to `SignInWithClaimsAsync`:

```csharp
await _signInManager.SignInWithClaimsAsync(user, properties, additionalClaims: []);
```

If you use `PasswordSignInAsync` (which does not accept properties), override `SignInWithClaimsAsync` in a custom `SignInManager` to inject the metadata.

### Reading Metadata

```csharp
var sessions = await _sessionManagementService.QuerySessionsAsync(
    new SessionQuery { SubjectId = "12345" });

foreach (var session in sessions.Results)
{
    if (session.AuthenticationTicket.Properties.Items
        .TryGetValue("device_name", out var deviceName))
    {
        // use deviceName
    }
}
```

**Limitation**: custom metadata is **not indexed** by the built-in store — you cannot filter `SessionQuery` by it. Query by subject id, session id, or display name first, then inspect the tickets.

## Inactivity Timeout

### The Challenge

OpenID Connect does not natively provide distributed session management based on user inactivity. Multiple artifacts (cookies, refresh tokens, access tokens) have independent lifetimes controlled by different entities. Coordinating their expiration is non-trivial.

### Design: Centralized Session Tracking

Server-side sessions at IdentityServer provide the central record for monitoring user activity:

1. **Activity signals**: As the user's client uses refresh tokens, introspection, or userinfo, these protocol calls extend the server-side session automatically via an internal `ISessionCoordinationService` (this is an implementation detail, not a public API for consumers).
2. **Inactivity detection**: When no activity occurs within the session timeout, the session expires and cleanup is triggered (back-channel logout, token revocation).

### Configuration at IdentityServer

Three features must be enabled:

```csharp
// Program.cs
builder.Services.AddIdentityServer(options =>
{
    // 1. Enable server-side sessions
    // (done separately via .AddServerSideSessions())

    // 2. Coordinate client token lifetimes with the user session
    options.Authentication.CoordinateClientLifetimesWithUserSession = true;

    // 3. Also notify clients WITHOUT coordinated lifetimes when sessions expire
    // Defaults to false. Clients with a coordinated token lifetime are always
    // notified on expiry, regardless of this flag.
    options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true;
}).AddServerSideSessions();
```

**Note**: `ExpiredSessionsTriggerBackchannelLogout` defaults to `false`. When a server-side session expires, IdentityServer always revokes refresh/reference tokens and sends a back-channel logout notification to clients with a coordinated token lifetime (`CoordinateLifetimeWithUserSession`, or the global `CoordinateClientLifetimesWithUserSession`). Other clients in the session are only notified when you set the flag to `true`.

Alternatively, enable coordination per-client:

```csharp
var client = new Client
{
    ClientId = "my_app",
    CoordinateLifetimeWithUserSession = true
};
```

### Client-Side Configuration

| Client Type                               | How Activity Is Signaled                  | How Inactivity Is Detected                                     |
| ----------------------------------------- | ----------------------------------------- | -------------------------------------------------------------- |
| Client with refresh tokens                | Refresh token requests extend the session | Handle refresh token failure, or implement back-channel logout |
| Client with reference tokens (no refresh) | Introspection extends the session         | Handle `401` from API, or implement back-channel logout        |
| Client without access tokens              | Cannot signal activity                    | Must implement back-channel logout                             |

**Critical**: Configure access token lifetime to be shorter than the server-side session lifetime at IdentityServer, so that refresh token usage naturally keeps the session alive.

## Session Expiration and Cleanup

When a session cookie expires without explicit logout, the server-side session record remains in the store. An automatic cleanup job periodically scans for and removes these expired records.

### Expiration Configuration Options

All options are on `options.ServerSideSessions`:

Options on `options.ServerSideSessions` (reference: https://docs.duendesoftware.com/identityserver/ui/server-side-sessions/session-expiration/): `RemoveExpiredSessions` (default `true`), `RemoveExpiredSessionsFrequency` (10 min), `RemoveExpiredSessionsBatchSize` (100), `ExpiredSessionsTriggerBackchannelLogout` (`false`; notify all clients in the session on expiry, coordinated-lifetime clients are always notified), `FuzzExpiredSessionRemovalStart` (`true`; randomizes the first run to avoid multi-instance conflicts).

**8.1:** with **Duende Storage** as operational store the cleanup job does not run; Duende Storage's background purge deletes expired sessions (IdentityServer then revokes tokens/sends back-channel logout), and `RemoveExpiredSessions*`, `FuzzExpiredSessionRemovalStart` and `ServerSideSessions.Lease` have no effect. Notification latency follows `StoragePurgeOptions.PurgeInterval` (default 60 min). With Spaces registered, cleanup is coordinated across nodes by a lease (`ServerSideSessions.Lease`; `StoragePurgeOptions.Lease` for Duende Storage); in-memory stores still clean per node. Multi-node: share data protection keys and the operational store; custom stores' `GetAndRemoveExpiredSessionsAsync` must only return sessions it actually removed.

### Customizing the Cleanup Interval

```csharp
// Program.cs
builder.Services.AddIdentityServer(options => {
    options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromSeconds(60);
}).AddServerSideSessions();
```

### Disabling Automatic Cleanup

```csharp
builder.Services.AddIdentityServer(options => {
    options.ServerSideSessions.RemoveExpiredSessions = false;
}).AddServerSideSessions();
```

### Configuring Session Lifetime

The server-side session lifetime is inherited from the cookie authentication handler:

- **Default (no ASP.NET Identity)**: Controlled by `options.Authentication.CookieLifetime` (defaults to 10 hours)
- **With ASP.NET Core Identity**: Controlled by `ConfigureApplicationCookie(options => options.ExpireTimeSpan = ...)` (defaults to 14 days)

### Session Renewal and Absolute Lifetime Cap

With server-side sessions the **cookie expiration can extend beyond the configured lifetime**: IdentityServer calls `SignInAsync` whenever the session's client list changes (e.g. the user signs into an additional client), re-issuing the cookie and resetting its timer. Without server-side sessions, the cookie expiration is set once at login.

`UserSsoLifetime` and `AbsoluteRefreshTokenLifetime` are two separate limits counted from different starting points (`UserSsoLifetime` from login, checked only at the authorize endpoint; the refresh token from when it was issued), so together they do **not** give a strict cap measured from login (a client first authorized at hour 11 can refresh until hour 23). For a strict cap use `auth_time` + N as deadline: expire the client's cookie at it, reject token/refresh requests after it (custom token request validator), and limit access token lifetime to the time left. Combine:

- `Client.UserSsoLifetime` — forces interactive re-authentication after N seconds, regardless of cookie renewals.
- `Client.AbsoluteRefreshTokenLifetime` with `RefreshTokenExpiration = TokenExpiration.Absolute` — caps refresh-token-driven session extension.

```csharp
var client = new Client
{
    ClientId = "web.app",
    UserSsoLifetime = 8 * 3600,                 // re-auth after 8h
    AbsoluteRefreshTokenLifetime = 8 * 3600,
    RefreshTokenExpiration = TokenExpiration.Absolute,
};
```

## Session and Token Lifetime Recipes

Docs: https://docs.duendesoftware.com/identityserver/ui/server-side-sessions/session-lifetime-recipes/ . Settings: `Authentication.CookieLifetime` (10h), `CookieSlidingExpiration` (false), `Authentication.CoordinateClientLifetimesWithUserSession` (false), per-client `CoordinateLifetimeWithUserSession` (true/false wins over global; null falls back), `ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout`, `UserSsoLifetime`, refresh-token settings. With ASP.NET Core Identity use `ConfigureApplicationCookie` (`ExpireTimeSpan`/`SlidingExpiration`).
- Without coordination refresh tokens live independently of the session. With coordination: tokens/codes/CIBA requests of that client are removed at logout (no server-side sessions needed); on session expiry the cleanup job removes them and sends back-channel logout to coordinated clients even if `ExpiredSessionsTriggerBackchannelLogout` is false; on token use (needs server-side sessions) refresh/userinfo/introspection with a `sid` checks the session exists (else `invalid_grant`) and **extends the session** by its original duration, so a refreshing client keeps the session alive.
- The extension only renews the browser cookie on the user's next IdentityServer request, and only if `CookieSlidingExpiration` is true and the cookie is persistent.
- Coordination ends refresh tokens early but never makes them live longer.
- Recipes: (1) tokens die at logout → enable coordination; (2) sliding inactivity timeout across apps → `CookieLifetime` = idle window, `CookieSlidingExpiration = true`, coordination on, `ExpiredSessionsTriggerBackchannelLogout = true`, short access tokens, sliding refresh tokens, treat failed refresh as session end + back-channel logout (JWT access tokens can't be revoked); (3) hard max → see strict cap above; (4) long-lived offline access → set `CoordinateLifetimeWithUserSession = false` on that client.

## Dynamic Identity Providers

### Edition Requirements

Dynamic identity providers are part of the **Duende IdentityServer Advanced and Custom Edition** (and legacy Enterprise).

### Why

Static `AddOpenIdConnect()` handlers hurt DI performance at scale and need a restart to change; dynamic providers load from a store at runtime.

### Store Options

| Store                 | Implementation                     |
| --------------------- | ---------------------------------- |
| In-memory             | `AddInMemoryIdentityProviders()`   |
| Entity Framework Core | Via `ConfigurationDbContext`       |
| Duende Storage (preview) | `AddConfigurationStorage()`; includes `IIdentityProviderAdmin` for create/update/delete |
| Custom                | Implement `IIdentityProviderStore` |

The `IIdentityProviderStore` interface is read-only; EF Core and custom stores need your own mechanism to add/update/delete providers. Duende Storage ships `IIdentityProviderAdmin` for that (see `identityserver-duende-storage`).

With Duende Storage, call `AddOidcDynamicProvider()` / `AddSamlDynamicProvider()`: they register the built-in `idp:oidc` / `idp:saml` data-extension schema (required to validate `ExtendedProperties`). This only applies to the default in-memory schema store; with `AddDynamicSchemas()` create the schema yourself via `ISchemaAdmin`. Dynamic SAML providers take a single `SigningCertificateBase64`; for rollover, update the record with the new certificate. Provider secrets (e.g. `ClientSecret`) are stored recoverably, not hashed or field-encrypted: protect the database.

### Adding a Dynamic OIDC Provider (In-Memory)

```csharp
// Program.cs
builder.Services.AddIdentityServer()
    .AddInMemoryIdentityProviders(new[]
    {
        new OidcProvider
        {
            Scheme = "oidc",
            DisplayName = "Sample provider",
            Enabled = true,
            // ... more properties
        }
    });
```

### Adding a Dynamic OIDC Provider (Entity Framework)

```csharp
// SeedData.cs
private static async Task SeedDynamicProviders(ConfigurationDbContext context)
{
    if (!context.IdentityProviders.Any())
    {
        context.IdentityProviders.Add(new OidcProvider
        {
            Scheme = "demoidsrv",
            DisplayName = "IdentityServer (dynamic)",
            Authority = "https://demo.duendesoftware.com",
            ClientId = "login",
        }.ToEntity());

        await context.SaveChangesAsync();
    }
}
```

### Caching Dynamic Providers

By default, dynamic provider configuration is loaded from the store on every request. Enable caching:

- **EF stores**: Use `AddConfigurationStoreCache()`
- **Custom stores**: Use `AddIdentityProviderStoreCache<T>()`

### Listing Dynamic Providers on the Login Page

Merge static and dynamic providers:

```csharp
// Login.cshtml.cs
var schemes = await _schemeProvider.GetAllSchemesAsync();

var providers = schemes
    .Where(x => x.DisplayName != null)
    .Select(x => new ExternalProvider
    {
        DisplayName = x.DisplayName ?? x.Name,
        AuthenticationScheme = x.Name
    }).ToList();

var dynamicSchemes = (await _identityProviderStore.GetAllSchemeNamesAsync())
    .Where(x => x.Enabled)
    .Select(x => new ExternalProvider
    {
        AuthenticationScheme = x.Scheme,
        DisplayName = x.DisplayName
    });

providers.AddRange(dynamicSchemes);
```

### Dynamic Providers With Spaces (8.1)

With Spaces, dynamic provider options and change tracking are cached per space (same scheme can have different settings per space; store changes apply without restart). Register custom provider types via `AddDynamicProvider` (not `DynamicProviders.AddProviderType` alone) and keep IdentityServer's `IOptionsMonitorCache<TOptions>`; replacing it fails startup with `OptionsValidationException` when Spaces is configured. Dynamic providers need a compatible license key for legacy Enterprise customers. SAML dynamic providers (`AddSamlDynamicProvider()` + `SamlProvider`): see `identityserver-saml` and https://docs.duendesoftware.com/identityserver/ui/login/saml-provider/ .

### Callback Path Convention

Dynamic providers follow the convention `~/federation/{scheme}/{suffix}`:

| Path                                    | Purpose                                            |
| --------------------------------------- | -------------------------------------------------- |
| `/federation/{scheme}/signin`           | OIDC redirect URI (`CallbackPath`)                 |
| `/federation/{scheme}/signout-callback` | Post-logout redirect URI (`SignedOutCallbackPath`) |
| `/federation/{scheme}/signout`          | Front-channel logout URI (`RemoteSignOutPath`)     |

Customize the prefix:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.DynamicProviders.PathPrefix = "/fed";
});
```

### Custom (Non-OIDC) Dynamic Providers

To add providers like Google or SAML:

**Step 1**: Create a custom `IdentityProvider` type:

```csharp
public class GoogleIdentityProvider : IdentityProvider
{
    public const string ProviderType = "google";

    public GoogleIdentityProvider() : base(ProviderType) { }

    public string? ClientId
    {
        get => this["ClientId"];
        set => this["ClientId"] = value;
    }

    public string? ClientSecret
    {
        get => this["ClientSecret"];
        set => this["ClientSecret"] = value;
    }
}
```

**Step 2**: Register the handler mapping:

```csharp
// Program.cs
builder.Services.AddIdentityServer(options =>
{
    options.DynamicProviders
        .AddProviderType<GoogleHandler, GoogleOptions, GoogleIdentityProvider>(
            GoogleIdentityProvider.ProviderType);
});
```

**Step 3**: Configure options mapping:

```csharp
class GoogleDynamicConfigureOptions
    : ConfigureAuthenticationOptions<GoogleOptions, GoogleIdentityProvider>
{
    public GoogleDynamicConfigureOptions(IHttpContextAccessor httpContextAccessor,
        ILogger<GoogleDynamicConfigureOptions> logger) : base(httpContextAccessor, logger) { }

    protected override void Configure(
        ConfigureAuthenticationContext<GoogleOptions, GoogleIdentityProvider> context)
    {
        var googleProvider = context.IdentityProvider;
        var googleOptions = context.AuthenticationOptions;

        googleOptions.ClientId = googleProvider.ClientId;
        googleOptions.ClientSecret = googleProvider.ClientSecret;
        googleOptions.SignInScheme = context.DynamicProviderOptions.SignInScheme;
        googleOptions.CallbackPath = context.PathPrefix + "/signin";
    }
}
```

Register it:

```csharp
builder.Services.ConfigureOptions<GoogleDynamicConfigureOptions>();
```

### Customizing OpenIdConnectOptions for Dynamic Providers

Implement `IConfigureNamedOptions<OpenIdConnectOptions>` for per-scheme customization:

```csharp
public class CustomConfig : IConfigureNamedOptions<OpenIdConnectOptions>
{
    public void Configure(string name, OpenIdConnectOptions options)
    {
        if (name == "MyScheme")
        {
            // customize options
        }
    }

    public void Configure(OpenIdConnectOptions options) { }
}
```

Register: `builder.Services.ConfigureOptions<CustomConfig>();`

For customizations that need access to the `OidcProvider` data (e.g., the `Properties` bag), derive from `ConfigureAuthenticationOptions<OpenIdConnectOptions, OidcProvider>` instead.

## CIBA (Client Initiated Backchannel Authentication)

### Edition Requirements

CIBA is part of the **Duende IdentityServer Standard, Advanced and Custom Edition** (and legacy Enterprise).

### What Is CIBA?

CIBA allows a user to authenticate on a different device than the one running the client application. Example: a user at a bank kiosk authenticates via their mobile phone.

### CIBA Flow

1. **Client** sends a backchannel authentication request to IdentityServer's `/connect/ciba` endpoint
2. **IdentityServer** validates the request and identifies the user via `IBackchannelAuthenticationUserValidator` (you must implement this)
3. **IdentityServer** creates a pending login request in the `IBackchannelAuthenticationRequestStore`
4. **IdentityServer** notifies the user via `IBackchannelAuthenticationUserNotificationService` (you must implement this — e.g., push notification, email, SMS)
5. **User** reviews and approves/denies the request; your UI calls `IBackchannelAuthenticationInteractionService.CompleteLoginRequestAsync`
6. **Client** polls the token endpoint and receives tokens (or an error if denied/timed out)

### Required Implementations

| Interface                                           | Your Responsibility                                                             |
| --------------------------------------------------- | ------------------------------------------------------------------------------- |
| `IBackchannelAuthenticationUserValidator`           | Validate the request and return the user's `sub` claim                          |
| `IBackchannelAuthenticationUserNotificationService` | Notify the user (push, email, SMS, etc.) with the `BackchannelUserLoginRequest` |

### Client Configuration

```csharp
var client = new Client
{
    ClientId = "kiosk.app",
    AllowedGrantTypes = GrantTypes.Ciba,   // CIBA grant
    // ClientSecrets, AllowedScopes, etc.
};
```

The client calls the backchannel authentication endpoint, receives an `auth_req_id`, then polls the token endpoint (`poll` mode). It must handle `authorization_pending`, `slow_down`, expiration, and user denial.

### User Notification Service

```csharp
public class UserNotificationService : IBackchannelAuthenticationUserNotificationService
{
    public Task SendLoginRequestAsync(BackchannelUserLoginRequest request, CancellationToken ct)
    {
        // request.Subject.GetSubjectId() — the user to notify
        // request.InternalId            — sensitive handle to the pending request
        // request.BindingMessage        — show to user; compared on both devices
        // Deliver a push/SMS/email linking to your approval UI.
        return Task.CompletedTask;
    }
}
```

Register it:

```csharp
builder.Services.AddIdentityServer()
    .AddBackchannelAuthenticationUserNotificationService<UserNotificationService>();
```

The built-in no-op implementation just logs a URL for testing — **replace it in production**. Treat `InternalId` as sensitive; never surface it in the notification. The user compares the `BindingMessage` shown on both the consumption device and their authentication device.

### Approval UI

Use `IBackchannelAuthenticationInteractionService`:

```csharp
// List this user's pending CIBA requests
var pending = await _cibaInteraction.GetPendingLoginRequestsForCurrentUserAsync(ct);

// Reload one by internal id and verify ownership
var request = await _cibaInteraction.GetLoginRequestByInternalIdAsync(internalId, ct);
if (request.Subject.GetSubjectId() != currentUserSubjectId) return Forbid();

// Approve with consented scopes (a subset is allowed)
await _cibaInteraction.CompleteLoginRequestAsync(
    new CompleteBackchannelLoginRequest(internalId)
    {
        ScopesValuesConsented = request.ValidatedResources.RawScopeValues,
    }, ct);
await _events.RaiseAsync(new ConsentGrantedEvent(/* ... */));

// Deny: leave ScopesValuesConsented empty/null
await _cibaInteraction.CompleteLoginRequestAsync(
    new CompleteBackchannelLoginRequest(internalId) { ScopesValuesConsented = null }, ct);
await _events.RaiseAsync(new ConsentDeniedEvent(/* ... */));
```

The server **rejects any scope not present in the original CIBA request**. Raise `ConsentGrantedEvent` / `ConsentDeniedEvent` for audit.

IdentityServer supports the `poll` mode for clients to obtain results.

## Common Anti-Patterns

- ❌ Using in-memory session store in production — sessions are lost on restart
- ✅ Use Entity Framework Core or a custom durable store for production

- ❌ Registering hundreds of static authentication handlers via `AddOpenIdConnect()`
- ✅ Use dynamic identity providers for scalable provider management

- ❌ Assuming inactivity timeout works automatically without enabling `CoordinateClientLifetimesWithUserSession`
- ✅ Explicitly enable coordination at the global or per-client level

- ❌ Using `QuerySessionsAsync` for simple session listing
- ✅ Prefer `GetSessionsAsync` — it is faster; use `QuerySessionsAsync` only for advanced filtering

- ❌ Forgetting to implement `IBackchannelAuthenticationUserValidator` and `IBackchannelAuthenticationUserNotificationService` for CIBA
- ✅ Both interfaces must be implemented and registered in DI — IdentityServer does not provide defaults

## Common Pitfalls

1. **Registration order matters**: `AddServerSideSessions()` must be called after any custom `IRefreshTokenService` registration.

2. **Data Protection dependency**: Server-side session data is protected using ASP.NET Core Data Protection. Ensure Data Protection keys are persisted and shared across load-balanced instances.

3. **Session expiration vs cookie expiration**: The server-side session has its own lifetime. When a session expires server-side, the user's cookie becomes invalid even if the cookie itself hasn't expired.

4. **Dynamic provider store is read-only**: `IIdentityProviderStore` only has query methods. To add/update/delete providers, use `ConfigurationDbContext` directly (for EF) or your own mechanism (for custom stores).

5. **CIBA requires Standard/Advanced edition (or legacy Enterprise)**: Attempting to use CIBA features without a license that includes it will fail at runtime.

6. **Access token lifetime must be shorter than session timeout**: For inactivity timeout to work, refresh token usage must happen regularly enough to signal activity. If the access token lives longer than the session timeout, the client won't refresh in time.
