---
name: identityserver-dcr
description: "Configuring Dynamic Client Registration (DCR) in Duende IdentityServer: endpoint setup, authorization policies, custom validation with DynamicClientRegistrationValidator, software statement validation, IClientConfigurationStore, and separate DCR hosting."
invocable: false
---

# Dynamic Client Registration (DCR)

## When to Use This Skill

- Setting up Dynamic Client Registration (DCR) at `/connect/dcr`
- Securing the DCR endpoint with authorization policies
- Customizing DCR validation with `DynamicClientRegistrationValidator`
- Implementing software statement validation
- Persisting dynamically registered clients with `IClientConfigurationStore`
- Hosting DCR in a separate application from IdentityServer

## Core Principles

- DCR requires the `Duende.IdentityServer.Configuration` NuGet package
- Requires **Standard Edition** or higher (Business (legacy), Enterprise (legacy), Standard, Advanced, Custom); legacy customers need a [compatible license key](https://docs.duendesoftware.com/general/licensing/#new-license-key-file-format)
- Always secure the `/connect/dcr` endpoint with an authorization policy — never expose it unauthenticated
- Enforce PKCE and restrict allowed grant types in the DCR validator
- Use persistent stores (database) for dynamically registered clients in production

Docs:
- DCR: https://docs.duendesoftware.com/identityserver/configuration/dcr/
- Options (v8): https://docs.duendesoftware.com/identityserver/reference/v8/dcr/options/
- Validation (v8): https://docs.duendesoftware.com/identityserver/reference/v8/dcr/validation/
- Request processing (v8): https://docs.duendesoftware.com/identityserver/reference/v8/dcr/processing/
- Response (v8): https://docs.duendesoftware.com/identityserver/reference/v8/dcr/response/
- Client store (v8): https://docs.duendesoftware.com/identityserver/reference/v8/dcr/store/
- Models (v8): https://docs.duendesoftware.com/identityserver/reference/v8/dcr/models/

## Overview

Dynamic Client Registration allows clients to register themselves at the `/connect/dcr` endpoint per RFC 7591. This feature is part of the Business (legacy), Enterprise (legacy), Standard, Advanced and Custom editions and has been available since version 6.3. Legacy-edition customers need a compatible (new-format) license key to enable it; contact Duende to get one. Use the same license key for IdentityServer and the DCR Configuration API (no additional license).

DCR uses a separate NuGet package and can be hosted in the same application as IdentityServer or in a separate host.

### Setup

```bash
dotnet add package Duende.IdentityServer.Configuration
```

```csharp
// Program.cs
builder.Services.AddIdentityServer()
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes);

builder.Services.AddIdentityServerConfiguration();

var app = builder.Build();

app.UseIdentityServer();
app.UseAuthorization();

app.MapDynamicClientRegistration();

app.Run();
```

`MapDynamicClientRegistration()` is an endpoint-routing extension from the **`Duende.IdentityServer.Configuration`** package (separate from `Duende.IdentityServer`). Call it where you configure the pipeline/endpoint routing — in the quickstart/template hosts this is the `ConfigurePipeline()` method (`HostingExtensions.cs`), alongside `UseIdentityServer()`. `AddIdentityServerConfiguration()` registers the DCR services; `MapDynamicClientRegistration()` maps the `/connect/dcr` endpoint. Both are required.

### Securing the DCR Endpoint

Apply standard ASP.NET Core authorization policies to the DCR endpoint:

```csharp
// Using JWT bearer for the DCR endpoint
builder.Services.AddAuthentication()
    .AddJwtBearer("dcr", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "IdentityServer.Configuration";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("dcr", policy =>
    {
        policy.AddAuthenticationSchemes("dcr");
        policy.RequireAuthenticatedUser();
        policy.RequireClaim("scope", "IdentityServer.Configuration");
    });
});

app.MapDynamicClientRegistration()
    .RequireAuthorization("dcr");
```

### DCR Request and Response

**Registration request:**

```
POST /connect/dcr HTTP/1.1
Content-Type: application/json
Authorization: Bearer <access_token>

{
    "client_name": "My Dynamic App",
    "redirect_uris": ["https://app.example.com/callback"],
    "grant_types": ["authorization_code"],
    "response_types": ["code"],
    "token_endpoint_auth_method": "client_secret_basic"
}
```

**Registration response:** RFC 7591 JSON with `client_id`, generated `client_secret`, echoed metadata, `registration_client_uri` and `registration_access_token`. Details: [DCR response](https://docs.duendesoftware.com/identityserver/reference/v8/dcr/response/).

### Customizing DCR Validation

Extend `DynamicClientRegistrationValidator` and override its virtual step methods. Each step takes a `DynamicClientRegistrationContext` and returns `Task<IStepResult>`; return `StepResult.Success()` or `StepResult.Failure(errorDescription[, error])` (default error code `invalid_client_metadata`). Step names, in order: `ValidateSoftwareStatementAsync`, `SetGrantTypesAsync`, `SetRedirectUrisAsync`, `SetScopesAsync`, `SetDefaultScopes`, `SetSecretsAsync`, `SetClientNameAsync`, `SetLogoutParametersAsync`, `SetMaxAgeAsync`, `SetUserInterfaceProperties`, `SetPublicClientProperties`, `SetAccessTokenProperties`, `SetIdTokenProperties`, `SetServerSideSessionProperties` (reference/v8/dcr/validation.md).

```csharp
public class CustomDcrValidator : DynamicClientRegistrationValidator
{
    protected override async Task<IStepResult> SetGrantTypesAsync(
        DynamicClientRegistrationContext context)
    {
        // Only allow authorization_code
        if (context.Request.GrantTypes?.Any(gt => gt != "authorization_code") == true)
        {
            return await StepResult.Failure("Grant type not allowed");
        }

        return await base.SetGrantTypesAsync(context);
    }

    protected override async Task<IStepResult> SetRedirectUrisAsync(
        DynamicClientRegistrationContext context)
    {
        // Enforce HTTPS redirect URIs
        if (context.Request.RedirectUris?.Any(
                u => !u.ToString().StartsWith("https://", StringComparison.OrdinalIgnoreCase)) == true)
        {
            return await StepResult.Failure("Redirect URIs must use HTTPS");
        }

        return await base.SetRedirectUrisAsync(context);
    }

    protected override async Task<IStepResult> SetAccessTokenProperties(
        DynamicClientRegistrationContext context)
    {
        var result = await base.SetAccessTokenProperties(context);
        if (result is not SuccessfulStep) return result;

        // Set defaults for dynamically registered clients
        context.Client.RequirePkce = true;
        context.Client.AllowOfflineAccess = false;
        context.Client.AccessTokenLifetime = 300; // 5 minutes

        return result;
    }
}
```

Register it as the validator implementation with standard DI (the docs don't define a dedicated builder extension):

```csharp
builder.Services.AddIdentityServerConfiguration();
builder.Services.AddTransient<IDynamicClientRegistrationValidator, CustomDcrValidator>();
```

### DynamicClientRegistrationContext

Validation methods receive a context with `Client` (the `Client` being built), `Request` (raw DCR request), `Caller` (authenticated `ClaimsPrincipal`) and `Items` (data shared between steps). See [DCR validation (v8)](https://docs.duendesoftware.com/identityserver/reference/v8/dcr/validation/).

### Software Statements

Software statements are signed JWTs that contain pre-approved client metadata. Validate them by overriding `ValidateSoftwareStatementAsync`:

```csharp
public class SoftwareStatementDcrValidator : DynamicClientRegistrationValidator
{
    protected override async Task<IStepResult> ValidateSoftwareStatementAsync(
        DynamicClientRegistrationContext context)
    {
        var softwareStatement = context.Request.SoftwareStatement;
        if (string.IsNullOrEmpty(softwareStatement))
        {
            return await StepResult.Failure("Software statement required");
        }

        var handler = new JsonWebTokenHandler();
        var validationResult = await handler.ValidateTokenAsync(
            softwareStatement,
            new TokenValidationParameters
            {
                ValidIssuer = "https://trusted-authority.example.com",
                IssuerSigningKeys = await GetTrustedKeysAsync(),
                ValidateLifetime = true
            });

        if (!validationResult.IsValid)
        {
            return await StepResult.Failure("Invalid software statement");
        }

        // Apply claims from software statement to the client
        var claims = validationResult.ClaimsIdentity;
        context.Client.ClientName = claims.FindFirst("software_name")?.Value;

        return await base.ValidateSoftwareStatementAsync(context);
    }
}
```

### Other DCR Extensibility Points

| Interface                                     | Purpose                                  |
| --------------------------------------------- | ---------------------------------------- |
| `IDynamicClientRegistrationRequestProcessor`  | Process the DCR request (extend default) |
| `IDynamicClientRegistrationResponseGenerator` | Customize the DCR response               |

### Client Configuration Store

**Never use in-memory stores for dynamically registered clients in production** (registrations are lost on restart and not shared across nodes). DCR needs a persistent store for dynamically registered clients. Use the Entity Framework implementation:

```bash
dotnet add package Duende.IdentityServer.Configuration.EntityFramework
```

```csharp
builder.Services.AddIdentityServerConfiguration()
    .AddClientConfigurationStore();
```

Or implement `IClientConfigurationStore` for a custom backing store. Per the docs (reference/v8/dcr/store.md) the interface has a single member, `AddAsync(...)`; there are no Find/Update/Delete methods:

```csharp
public class CustomClientConfigurationStore : IClientConfigurationStore
{
    public async Task AddAsync(Client client)
    {
        // Persist the dynamically registered client
    }
}
```

### Separate DCR Host

DCR can be hosted in a separate application from IdentityServer:

```csharp
// Separate DCR host — Program.cs
builder.Services.AddIdentityServerConfiguration()
    .AddClientConfigurationStore();

builder.Services.AddAuthentication()
    .AddJwtBearer("dcr", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "IdentityServer.Configuration";
    });

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();
app.MapDynamicClientRegistration().RequireAuthorization("dcr");

app.Run();
```

## Common Anti-Patterns

- **Exposing the DCR endpoint without authentication** — Always secure `/connect/dcr` with an authorization policy.

- **Allowing dynamically registered clients to use any grant type** — Restrict allowed grant types and enforce PKCE in the DCR validator.

- **Using in-memory stores for DCR clients in production** — Use persistent stores (database) for production deployments.

## Common Pitfalls

1. **Edition requirement**: `AddIdentityServerConfiguration()` requires a Standard (or legacy Business/Enterprise), Advanced or Custom edition license. Community Edition does not support DCR. Legacy Business/Enterprise customers need a compatible new-format license key. The same key is used for IdentityServer and the Configuration API.

2. **Client secrets**: Dynamically registered clients receive generated secrets. Ensure your `IClientConfigurationStore` stores these securely (hashed, not plaintext).

3. **Software statement trust**: Software statements must be validated against a trusted signing key. Do not accept software statements signed by unknown issuers.

4. **Separate host connectivity**: When hosting DCR separately, it must be able to communicate with IdentityServer's data stores. Ensure the `IClientConfigurationStore` is backed by the same database that IdentityServer reads from (or uses a shared data layer).

## Related Skills

- `identityserver-configuration` — IdentityServer host configuration, client types, grant types, secret management, and resource configuration
- `identityserver-saml` — SAML 2.0 Identity Provider (the other advanced IdentityServer feature)
- `identityserver-stores` — Persistent store patterns (useful for custom `IClientConfigurationStore`)
- `aspnetcore-authorization` — Authorization policies for securing the DCR endpoint
- `identity-security-hardening` — Security hardening including HTTPS enforcement
