# Login smoke test with `HttpClient` and AngleSharp

You don't need a headless browser. Drive the interactive flow with a **cookie-aware `HttpClient`**, and read the login form with **AngleSharp** (an HTML parser). Each step is a plain HTTP call:

1. Request a protected page.
2. Follow the redirects to IdentityServer's login page.
3. Read the antiforgery token from the form.
4. Post the credentials back to the form's action.
5. Follow the redirects back to the app.

## Package

```
dotnet add package AngleSharp
```

## Test

```csharp
using System.Net;
using AngleSharp.Html.Parser;

public class LoginSmokeTests
{
    // Read the environment and credentials from configuration or CI secrets. Never hard-code real passwords.
    private static readonly Uri AppUrl =
        new(Environment.GetEnvironmentVariable("SMOKE_APP_URL") ?? "https://app.example.com");
    private static readonly string Username = Environment.GetEnvironmentVariable("SMOKE_USER") ?? "alice";
    private static readonly string Password = Environment.GetEnvironmentVariable("SMOKE_PASSWORD") ?? "alice";

    [Fact]
    public async Task User_can_log_in_via_the_login_form()
    {
        // Cookie-aware client, so antiforgery, OIDC correlation/nonce and auth cookies flow between requests
        var cookies = new CookieContainer();
        using var handler = new HttpClientHandler
        {
            CookieContainer = cookies,
            AllowAutoRedirect = true
        };
        using var client = new HttpClient(handler) { BaseAddress = AppUrl };

        // 1) Protected URL -> /connect/authorize -> IdentityServer login page
        var loginPage = await client.GetAsync("/protected");
        loginPage.EnsureSuccessStatusCode();
        Assert.Contains("/Account/Login", loginPage.RequestMessage!.RequestUri!.AbsolutePath,
            StringComparison.OrdinalIgnoreCase);

        // 2) Parse the login form and read the antiforgery token
        var html = await loginPage.Content.ReadAsStringAsync();
        var doc = await new HtmlParser().ParseDocumentAsync(html);
        var form = doc.QuerySelector("form")!;
        var antiforgery = form.QuerySelector("input[name='__RequestVerificationToken']")!
            .GetAttribute("value")!;

        // Keep the hidden fields (for example Input.ReturnUrl) so the flow can return to the app
        var fields = form.QuerySelectorAll("input[type='hidden']")
            .Where(i => i.GetAttribute("name") is not null)
            .ToDictionary(i => i.GetAttribute("name")!, i => i.GetAttribute("value") ?? "");

        fields["Username"] = Username;   // or "Input.Username" in newer Razor Pages templates
        fields["Password"] = Password;   // or "Input.Password"
        fields["__RequestVerificationToken"] = antiforgery;
        fields["button"] = "login";       // or "Input.Button"

        // 3) POST to the form's action, resolved against the login page URL
        var action = new Uri(loginPage.RequestMessage.RequestUri!, form.GetAttribute("action") ?? "");
        var result = await client.PostAsync(action, new FormUrlEncodedContent(fields));

        // 4) Success: redirected (via /signin-oidc) back to the app host, authenticated
        Assert.True(result.IsSuccessStatusCode, $"Final status {(int)result.StatusCode}");
        Assert.Equal(AppUrl.Host, result.RequestMessage!.RequestUri!.Host);
    }
}
```

## Notes and pitfalls

- **Form fields:** the names `Username`, `Password`, `__RequestVerificationToken` and `button=login` assume the default template login form. Adjust them, and the CSS selectors, if you customised the UI. Newer templates use `Input.Username`, `Input.Password` and `Input.Button`.
- **Form posts:** the app's `/signin-oidc` callback may use `response_mode=form_post`. In that case IdentityServer returns an auto-submitting HTML form instead of a redirect. Parse that form too (its `action`, plus the `code`, `state` and `id_token` inputs) and POST it to the app. For a step-by-step trace, use `AllowAutoRedirect = false` and follow the `Location` headers yourself.
- **Test account:** use a dedicated smoke-test account with minimal permissions and no MFA, and store its credentials as CI secrets.
- **Scope of the test:** this confirms the deployed authorize, login, callback and session chain works. It doesn't check individual claims. Use in-process `WebApplicationFactory` tests for that.
- **Failure messages:** when an assertion fails, include the final URL and status, and part of the response HTML. That makes broken deployments, such as a wrong redirect URI or `invalid_client`, quick to diagnose.
