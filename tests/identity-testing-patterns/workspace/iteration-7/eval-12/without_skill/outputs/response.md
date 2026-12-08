# Post-deployment login smoke test with only HttpClient

You can run the authorization code + PKCE flow yourself with a cookie-aware `HttpClient`:

1. Check discovery.
2. Start `/connect/authorize` and follow redirects to the login page.
3. Read the login form, including its antiforgery token, and post the test user's credentials.
4. Follow redirects (consent may appear) until you reach the redirect_uri, without following that last hop.
5. Exchange the code at `/connect/token` and check the tokens.

You need a dedicated smoke-test **client** (code flow, PKCE, a redirect URI that the test never actually calls, and no consent) and a dedicated **test user** with a secret password. Keep these in CI secrets, not in code.

## Code (xUnit, .NET)

```csharp
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Duende.IdentityModel;
using Duende.IdentityModel.Client;

public class LoginSmokeTests
{
    private static readonly string Authority = Env("SMOKE_AUTHORITY");          // https://login.example.com
    private static readonly string ClientId = Env("SMOKE_CLIENT_ID");           // smoke.client
    private static readonly string RedirectUri = Env("SMOKE_REDIRECT_URI");     // https://localhost/smoke-callback
    private static readonly string Username = Env("SMOKE_USERNAME");
    private static readonly string Password = Env("SMOKE_PASSWORD");

    private static string Env(string name) =>
        Environment.GetEnvironmentVariable(name) ?? throw new InvalidOperationException($"{name} not set");

    [Fact]
    public async Task User_can_log_in_and_receive_tokens()
    {
        var cookies = new CookieContainer();
        using var handler = new HttpClientHandler { CookieContainer = cookies, AllowAutoRedirect = false };
        using var http = new HttpClient(handler) { BaseAddress = new Uri(Authority), Timeout = TimeSpan.FromSeconds(30) };

        // 1. Discovery
        var disco = await http.GetDiscoveryDocumentAsync(Authority);
        Assert.False(disco.IsError, disco.Error);

        // 2. Authorize request with PKCE + state + nonce
        var verifier = CryptoRandom.CreateUniqueId(32);
        var challenge = Base64Url.Encode(SHA256.HashData(Encoding.ASCII.GetBytes(verifier)));
        var state = CryptoRandom.CreateUniqueId();
        var nonce = CryptoRandom.CreateUniqueId();

        var authorizeUrl = new RequestUrl(disco.AuthorizeEndpoint).CreateAuthorizeUrl(
            clientId: ClientId,
            responseType: "code",
            scope: "openid profile",
            redirectUri: RedirectUri,
            state: state,
            nonce: nonce,
            codeChallenge: challenge,
            codeChallengeMethod: "S256");

        // Follow redirects by hand until we land on an HTML page (the login page)
        var response = await FollowUntilHtml(http, new Uri(authorizeUrl));
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var loginUri = response.RequestMessage!.RequestUri!;
        var html = await response.Content.ReadAsStringAsync();

        // 3. Read the form and post the credentials
        var form = ParseHiddenInputs(html);                     // includes __RequestVerificationToken, ReturnUrl
        form["Input.Username"] = Username;                      // field names depend on your login UI
        form["Input.Password"] = Password;
        form["Input.Button"] = "login";

        var action = Regex.Match(html, "<form[^>]*action=\"([^\"]*)\"", RegexOptions.IgnoreCase).Groups[1].Value;
        var postUri = string.IsNullOrEmpty(action) ? loginUri : new Uri(loginUri, WebUtility.HtmlDecode(action));

        response = await http.PostAsync(postUri, new FormUrlEncodedContent(form));
        Assert.True(response.StatusCode == HttpStatusCode.Redirect || response.StatusCode == HttpStatusCode.Found,
            $"Login did not redirect (status {response.StatusCode}); credentials or form fields wrong?");

        // 4. Follow redirects until the redirect_uri appears; don't call the redirect_uri itself
        var location = response.Headers.Location!;
        for (var i = 0; i < 10 && !location.ToString().StartsWith(RedirectUri, StringComparison.OrdinalIgnoreCase); i++)
        {
            var next = location.IsAbsoluteUri ? location : new Uri(postUri, location);
            response = await http.GetAsync(next);
            Assert.True((int)response.StatusCode is >= 300 and < 400,
                $"Expected redirect at {next}, got {response.StatusCode} (consent page enabled?)");
            location = response.Headers.Location!;
        }

        var callback = new AuthorizeResponse(location.ToString());
        Assert.False(callback.IsError, callback.Error);
        Assert.Equal(state, callback.State);
        Assert.False(string.IsNullOrEmpty(callback.Code));

        // 5. Exchange the code
        var token = await http.RequestAuthorizationCodeTokenAsync(new AuthorizationCodeTokenRequest
        {
            Address = disco.TokenEndpoint,
            ClientId = ClientId,
            Code = callback.Code,
            RedirectUri = RedirectUri,
            CodeVerifier = verifier
        });

        Assert.False(token.IsError, token.Error);
        Assert.False(string.IsNullOrEmpty(token.IdentityToken));
        Assert.False(string.IsNullOrEmpty(token.AccessToken));

        // Optional: userinfo works with the access token
        var userInfo = await http.GetUserInfoAsync(new UserInfoRequest
        {
            Address = disco.UserInfoEndpoint, Token = token.AccessToken
        });
        Assert.False(userInfo.IsError, userInfo.Error);
    }

    private static async Task<HttpResponseMessage> FollowUntilHtml(HttpClient http, Uri uri)
    {
        for (var i = 0; i < 10; i++)
        {
            var res = await http.GetAsync(uri);
            if ((int)res.StatusCode is >= 300 and < 400 && res.Headers.Location is { } loc)
            {
                uri = loc.IsAbsoluteUri ? loc : new Uri(uri, loc);
                continue;
            }
            return res;
        }
        throw new InvalidOperationException("Too many redirects");
    }

    private static Dictionary<string, string> ParseHiddenInputs(string html)
    {
        var result = new Dictionary<string, string>();
        foreach (Match m in Regex.Matches(html, "<input[^>]*type=\"hidden\"[^>]*>", RegexOptions.IgnoreCase))
        {
            var name = Regex.Match(m.Value, "name=\"([^\"]*)\"").Groups[1].Value;
            var value = Regex.Match(m.Value, "value=\"([^\"]*)\"").Groups[1].Value;
            if (name.Length > 0) result[name] = WebUtility.HtmlDecode(value);
        }
        return result;
    }
}
```

For sturdier HTML parsing, use AngleSharp (`new HtmlParser().ParseDocument(html)`) instead of regex.

## Tips for deployed environments

- **Antiforgery:** the login form's `__RequestVerificationToken` must be posted back, and the antiforgery cookie must be sent with it. That's why you need the `CookieContainer`.
- **No consent, no MFA** for the smoke client and user, or the test has to handle those pages too.
- **Don't follow the final redirect** to the redirect_uri. Just read the code from the `Location` header. The redirect URI doesn't have to point at a running app.
- **Least privilege:** the smoke client only needs `openid profile`. Use a locked-down test account and rotate its password.
- **Lighter checks** you can run in the same job: discovery returns 200, the JWKS has keys, and a client credentials token request works.
- **Things that break the flow:** WAFs or bot protection (CAPTCHA) on the login page, external IdP redirects, and cookies marked `SameSite`/`Secure` on non-HTTPS URLs.
- Run it in your release pipeline after deployment, using `dotnet test --filter Category=Smoke` with environment variables for the settings.
