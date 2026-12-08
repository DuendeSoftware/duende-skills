# Configuring `kiosk.app` for CIBA (poll mode)

CIBA needs the Standard, Advanced or Custom Edition (or legacy Enterprise). IdentityServer supports **poll** mode: the client calls `/connect/ciba`, gets back an `auth_req_id`, then polls the token endpoint.

## Client

```csharp
new Client
{
    ClientId = "kiosk.app",
    ClientName = "Bank Kiosk Application",
    AllowedGrantTypes = GrantTypes.Ciba,     // urn:openid:params:grant-type:ciba
    RequireConsent = true,
    ClientSecrets = { new Secret("KioskSecret".Sha256()) },
    AllowedScopes = { "openid", "profile", "catalog.read" },
    CibaLifetime = 300,                      // optional: request lifetime (seconds)
    PollingInterval = 5                      // optional: min seconds between polls
}
```

## Interfaces you must implement

| Interface | Purpose |
|---|---|
| `IBackchannelAuthenticationUserValidator` | Works out which user the request is for (here from `login_hint`) and returns a principal with a `sub` claim. |
| `IBackchannelAuthenticationUserNotificationService` | Sends the user the login request, by push, SMS or email, so they can approve it on their own device. |

You'll also need an approval UI that calls `IBackchannelAuthenticationInteractionService.CompleteLoginRequestAsync`.

### User validator (login_hint)

```csharp
using System.Security.Claims;
using Duende.IdentityModel;
using Duende.IdentityServer.Validation;

public class LoginHintUserValidator(IUserRepository users) : IBackchannelAuthenticationUserValidator
{
    public async Task<BackchannelAuthenticationUserValidationResult> ValidateRequestAsync(
        BackchannelAuthenticationUserValidatorContext context)
    {
        var result = new BackchannelAuthenticationUserValidationResult();

        if (string.IsNullOrWhiteSpace(context.LoginHint))
        {
            result.Error = "unknown_user_id";
            return result;
        }

        var user = await users.FindByUsernameAsync(context.LoginHint);
        if (user is null)
        {
            result.Error = "unknown_user_id";
            return result;
        }

        result.Subject = new ClaimsPrincipal(new ClaimsIdentity(new[]
        {
            new Claim(JwtClaimTypes.Subject, user.SubjectId)
        }, "ciba"));
        return result;
    }
}
```

### Notification service (stub)

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Duende.IdentityServer.Extensions;

public class PushUserNotificationService(ILogger<PushUserNotificationService> logger)
    : IBackchannelAuthenticationUserNotificationService
{
    public Task SendLoginRequestAsync(BackchannelUserLoginRequest request, CancellationToken ct = default)
    {
        var sub = request.Subject.GetSubjectId();
        // TODO: send push/SMS/email to `sub` linking to /ciba/consent
        // Show request.BindingMessage and request.Client.ClientName.
        // Do NOT put request.InternalId in the message — it is a sensitive handle.
        logger.LogInformation("CIBA login request for {sub}, binding message {msg}",
            sub, request.BindingMessage);
        return Task.CompletedTask;
    }
}
```

## Registration

```csharp
builder.Services.AddIdentityServer()
    // ...
    .AddBackchannelAuthenticationUserValidator<LoginHintUserValidator>()
    .AddBackchannelAuthenticationUserNotificationService<PushUserNotificationService>();
```

## Client polling flow
1. The client POSTs to `/connect/ciba` with client authentication, `scope=openid profile catalog.read`, `login_hint=<username>` and, optionally, a `binding_message`.
2. It gets back `auth_req_id`, `expires_in` and `interval`.
3. It polls `/connect/token` with `grant_type=urn:openid:params:grant-type:ciba&auth_req_id=...`. The client has to handle these responses:
   - `authorization_pending`: keep polling.
   - `slow_down`: increase the polling interval.
   - `access_denied`: the user declined.
   - `expired_token`: the request timed out.

The built-in notification service only logs a URL, so replace it in production. Store pending CIBA requests in a durable operational store.
