# Debugging `invalid_client` at the Token Endpoint

`invalid_client` (RFC 6749 §5.2, usually HTTP 401) means one specific thing: **client authentication failed**. Either IdentityServer couldn't find the client, or it couldn't verify the client's credentials. It's *not* the error for a bad redirect URI, an expired code or a PKCE mismatch; those give `invalid_grant` / `invalid_request`. Not a disallowed scope or grant type either; those give `invalid_scope` / `unauthorized_client`. That narrows the search a lot.

## Step 1: Read the IdentityServer logs first
The response is deliberately vague, but the server log says exactly what failed. Turn on debug logging:
```json
"Logging": { "LogLevel": { "Duende.IdentityServer": "Debug" } }
```
Look for messages such as:
- `No client with id 'web.app' found` → registration or ID problem
- `Client secret validation failed for client: web.app` → secret problem
- `Invalid client secret` / `Secret validators could not validate secret`
- `No client secret found` → the client sent no secret, or sent it in a way the server didn't parse
- `Client is disabled` (`Enabled = false`)

## Step 2: Check discovery and the endpoint
- Can you reach `https://identity.example.com/.well-known/openid-configuration`?
- Are you posting to its `token_endpoint`, resolved from discovery rather than hardcoded? Check you're hitting the **right IdentityServer instance or environment**. A dev client often doesn't exist in staging.
- Check the `token_endpoint_auth_methods_supported` field.

## Step 3: Client ID
- The client ID must be an **exact, case-sensitive** match for `web.app`, with no trailing spaces or newlines from config.
- Make sure the client is actually loaded: in-memory config vs. the EF `ConfigurationDbContext`, the right database, and `Enabled = true`.

## Step 4: The secret (the most common cause)
- **Hashing on the server.** Secrets must be registered hashed: `new Secret("correct-secret".Sha256())`. A raw `new Secret("correct-secret")` stores plaintext, which never matches the hash IdentityServer computes. In the database, `ClientSecrets.Value` must contain the Base64 SHA-256 of the secret, not the plaintext.
- **Expiration.** `Secret.Expiration` is in the past.
- **Hidden characters.** Look for whitespace, wrong quotes, or a value taken from the wrong config source or environment variable. Log the *length* of the secret, never the value.
- **Secret type.** The secret is a `SharedSecret` while the client expects `private_key_jwt`/X509 or the reverse. With `private_key_jwt`, the assertion `aud` must be the issuer, and `client_assertion_type` must be correct.

## Step 5: How the credentials are sent
Use exactly **one** method:
```
# client_secret_basic (preferred)
Authorization: Basic base64(urlencode("web.app") + ":" + urlencode("correct-secret"))

# or client_secret_post
client_id=web.app&client_secret=correct-secret
```
Common bugs:
- Sending **both** a Basic header and body credentials.
- Not form-URL-encoding the ID or secret before Base64. Special characters like `+ : % /` in secrets break this.
- Using `Content-Type: application/json` instead of `application/x-www-form-urlencoded`.
- Sending a `GET` instead of a `POST`.

## Step 6: Reproduce outside the app
```bash
curl -i -X POST https://identity.example.com/connect/token \
  -u 'web.app:correct-secret' \
  -d grant_type=client_credentials -d scope=api1
```
For an authorization code client, the code may be expired. What matters is whether the error changes from `invalid_client` to `invalid_grant` or `unauthorized_client`. If it does, authentication now works.

Or use IdentityModel:
```csharp
var disco = await http.GetDiscoveryDocumentAsync("https://identity.example.com");
var r = await http.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
{
    Address = disco.TokenEndpoint,
    ClientId = "web.app",
    ClientSecret = "correct-secret",
    Scope = "api1"
});
Console.WriteLine($"{r.HttpStatusCode} {r.Error} {r.ErrorDescription}");
```
If curl works and the app doesn't, the problem is in the app's config (for example, OIDC handler `ClientSecret` binding).

## Step 7: Check the OIDC client config (ASP.NET Core)
```csharp
.AddOpenIdConnect("oidc", o =>
{
    o.Authority = builder.Configuration["IdentityServer:Authority"];
    o.ClientId = "web.app";
    o.ClientSecret = builder.Configuration["Oidc:ClientSecret"]; // null? -> "No client secret found"
    o.ResponseType = "code";
});
```
Confirm the configuration value actually resolves in this environment, through user-secrets, Key Vault or environment variables.

## Step 8: Fix the server registration
```csharp
new Client
{
    ClientId = "web.app",
    Enabled = true,
    ClientSecrets = { new Secret("correct-secret".Sha256()) },
    AllowedGrantTypes = GrantTypes.Code,
    RedirectUris = { "https://app.example.com/signin-oidc" },
    AllowedScopes = { "openid", "profile", "api1" }
}
```

## Once `invalid_client` is fixed, the rest of the checklist
If you then hit a different error, work through these in order:
1. **Redirect URI:** it must be an exact string match → `invalid_grant`.
2. **Scopes:** must be in `AllowedScopes` → `invalid_scope`.
3. **Grant type:** must be in `AllowedGrantTypes` → `unauthorized_client`.
4. **PKCE:** the `code_verifier` must match → `invalid_grant`.
5. **Code:** must be unused and unexpired.
6. **Clock skew.**
7. **HTTPS:** check proxy headers (`ForwardedHeaders`) so the issuer URL is correct.
8. **CORS:** only relevant for browser calls.

## Quick triage table
| Log message | Fix |
|---|---|
| No client found | Client ID typo, wrong environment or store, client not seeded |
| Secret validation failed | Missing `.Sha256()`, wrong or expired secret, encoding |
| No client secret found | Secret not sent, or sent using an unsupported method |
| Client disabled | `Enabled = true` |
