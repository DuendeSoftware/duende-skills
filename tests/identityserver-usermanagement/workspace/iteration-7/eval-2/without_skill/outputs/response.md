# Production SMTP OTP email dispatcher

Implement the dispatcher interface User Management uses to send OTP codes and register it in DI.

```csharp
public class SmtpOptions
{
    public string Host { get; set; } = "";
    public int Port { get; set; } = 587;
    public string User { get; set; } = "";
    public string Password { get; set; } = "";
    public string From { get; set; } = "";
}

public class SmtpOtpEmailDispatcher(IOptions<SmtpOptions> options, ILogger<SmtpOtpEmailDispatcher> logger)
    : IOtpEmailDispatcher
{
    public async Task SendAsync(string email, string code, CancellationToken ct = default)
    {
        var o = options.Value;
        using var client = new SmtpClient(o.Host, o.Port)
        {
            EnableSsl = true,
            Credentials = new NetworkCredential(o.User, o.Password)
        };
        using var msg = new MailMessage(o.From, email)
        {
            Subject = "Your sign-in code",
            Body = $"Your code is {code}. It expires in 10 minutes."
        };
        await client.SendMailAsync(msg, ct);
        logger.LogInformation("OTP sent to {Email}", email); // never log the code
    }
}
```
(Consider MailKit instead of `System.Net.Mail.SmtpClient`, which Microsoft no longer recommends.)

## Program.cs
```csharp
builder.Services.Configure<SmtpOptions>(builder.Configuration.GetSection("Smtp"));

builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddUserManagement();

builder.Services.AddTransient<IOtpEmailDispatcher, SmtpOtpEmailDispatcher>();
```

## Config
Keep credentials in user secrets / Key Vault / env vars, not appsettings:
```json
"Smtp": { "Host": "smtp.example.com", "Port": 587, "From": "no-reply@example.com" }
```

Production tips: use SPF/DKIM/DMARC, a transactional provider (SendGrid, SES), retries, rate limits, and never log OTP codes.
