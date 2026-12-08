# CIBA for kiosk.app (poll mode)

## Client

```csharp
new Client
{
    ClientId = "kiosk.app",
    ClientName = "Bank Kiosk Application",
    AllowedGrantTypes = GrantTypes.Ciba,     // "urn:openid:params:grant-type:ciba"
    RequireConsent = true,
    ClientSecrets = { new Secret("KioskSecret".Sha256()) },
    AllowedScopes = { "openid", "profile", "catalog.read" },
    AllowOfflineAccess = false,

    // Poll mode is the only mode Duende supports. The client polls the token endpoint.
    PollingInterval = 5,                       // seconds
    CibaLifetime = 300                         // request validity in seconds
}
```

The flow: the kiosk calls `POST /connect/ciba` with `login_hint`, `scope` and an optional `binding_message`. It gets back an `auth_req_id` and then polls `/connect/token` with `grant_type=urn:openid:params:grant-type:ciba`. Until the user decides, the token endpoint answers `authorization_pending` or `slow_down`.

## Interfaces you must implement

| Interface | Purpose |
|---|---|
| `IBackchannelAuthenticationUserValidator` | Resolves the user from `login_hint`, `id_token_hint` or `login_hint_token` |
| `IBackchannelAuthenticationUserNotificationService` | Notifies the user (push, SMS, email) that a login request is waiting |
| (use) `IBackchannelAuthenticationInteractionService` | In your UI, lists pending requests and completes them (approve or deny) |

## User validator

```csharp
using System.Security.Claims;
using Duende.IdentityModel;
using Duende.IdentityServer.Validation;

public class LoginHintUserValidator : IBackchannelAuthenticationUserValidator
{
    private readonly IUserRepository _users;
    public LoginHintUserValidator(IUserRepository users) => _users = users;

    public async Task<BackchannelAuthenticationUserValidationResult> ValidateRequestAsync(
        BackchannelAuthenticationUserValidatorContext context)
    {
        var result = new BackchannelAuthenticationUserValidationResult();

        if (string.IsNullOrWhiteSpace(context.LoginHint))
        {
            result.Error = "unknown_user_id";
            return result;
        }

        var user = await _users.FindByUsernameAsync(context.LoginHint);
        if (user is null)
        {
            result.Error = "unknown_user_id";
            return result;
        }

        result.Subject = new ClaimsPrincipal(new ClaimsIdentity(new[]
        {
            new Claim(JwtClaimTypes.Subject, user.SubjectId),
            new Claim(JwtClaimTypes.Name, user.Name)
        }, "ciba"));

        return result;
    }
}
```

## Notification service

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public class CibaNotificationService : IBackchannelAuthenticationUserNotificationService
{
    private readonly ILogger<CibaNotificationService> _logger;
    public CibaNotificationService(ILogger<CibaNotificationService> logger) => _logger = logger;

    public Task SendLoginRequestAsync(BackchannelUserLoginRequest request)
    {
        // TODO: send a push/SMS/email linking to e.g. https://identity.example.com/ciba?id={request.InternalId}
        _logger.LogInformation(
            "CIBA login request {Id} for {Sub} from {Client}, binding message: {Msg}",
            request.InternalId, request.Subject.FindFirst("sub")?.Value,
            request.Client.ClientId, request.BindingMessage);
        return Task.CompletedTask;
    }
}
```

## Registration

```csharp
builder.Services.AddIdentityServer()
    // ...
    .AddBackchannelAuthenticationUserValidator<LoginHintUserValidator>();

builder.Services.AddTransient<IBackchannelAuthenticationUserNotificationService, CibaNotificationService>();
```

Pending CIBA requests are stored in the persisted grant store, so use the EF operational store in production. You also need an approval page. That page signs the user in and calls `IBackchannelAuthenticationInteractionService.GetLoginRequestByInternalIdAsync` and then `CompleteLoginRequestAsync`. CIBA requires an IdentityServer Enterprise license.
