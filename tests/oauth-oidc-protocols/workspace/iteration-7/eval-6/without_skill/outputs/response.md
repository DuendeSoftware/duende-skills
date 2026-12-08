# Debugging `invalid_client` at the token endpoint

`invalid_client` means **client authentication failed**: the server couldn't identify or authenticate the client. It doesn't tell you anything about the code or the user. Work through these steps in order.

## 1. Read the server logs first
IdentityServer logs the actual reason, while the client only ever sees `invalid_client`. Raise the log level:
```json
"Logging": { "LogLevel": { "Duende.IdentityServer": "Debug" } }
```
Look for messages like "No client with id 'web.app' found", "Invalid client secret", "Client is disabled", "Secret expired" or "No client secret found".

## 2. Check the client ID
- Exact match is case-sensitive: `web.app` is not `Web.App`. Watch for trailing spaces.
- The client must exist in the store the server is actually using (in-memory or the EF database, and the right environment or connection string).
- `Enabled = true`.

## 3. Check the secret
- The server stores **hashes**: `new Secret("correct-secret".Sha256())`. A frequent bug is storing the plain text without `.Sha256()`, or hashing it twice on the client.
- The client sends the **plain** value `correct-secret`, not the hash.
- Check that the secret hasn't expired (`Expiration`) and has the right type (`SharedSecret`).
- Check for config problems: an environment variable or user-secret overriding the value, or whitespace and encoding issues.

## 4. Check how the client authenticates
- `client_secret_basic`: `Authorization: Basic base64(urlencode(client_id):urlencode(secret))`. Special characters must be form-URL-encoded before base64 encoding.
- `client_secret_post`: `client_id` and `client_secret` in the form body.
- Send credentials **once**, not both in the header and the body.
- If the server expects `private_key_jwt` (`JwtBearer` secret type) but you send a shared secret, it fails. The same applies the other way round.
- A public client with `RequireClientSecret = true` will also fail.

## 5. Reproduce outside your app
```bash
curl -v -X POST https://identity.example.com/connect/token \
  -u 'web.app:correct-secret' \
  -d grant_type=client_credentials -d scope=api1
```
or, for the code exchange, `-d grant_type=authorization_code -d code=... -d redirect_uri=... -d code_verifier=...`.
If curl works, the problem is in your client's configuration. If it fails, the problem is on the server side.

## 6. Check the endpoint and transport
- Use discovery (`/.well-known/openid-configuration`) to get the correct `token_endpoint`. Pointing at the wrong authority (dev or prod) is a common mistake.
- Proxies or load balancers can strip the `Authorization` header.
- Use `Content-Type: application/x-www-form-urlencoded`. JSON doesn't work.

## 7. Once `invalid_client` is fixed, the next errors you may see
- `unauthorized_client`: the grant type isn't in `AllowedGrantTypes`.
- `invalid_grant`: the code is expired or already used, the `redirect_uri` doesn't match, or the PKCE `code_verifier` is wrong.
- `invalid_scope`: the scope isn't in `AllowedScopes` or isn't defined.

## Reference client config
```csharp
new Client
{
    ClientId = "web.app",
    ClientSecrets = { new Secret("correct-secret".Sha256()) },
    AllowedGrantTypes = GrantTypes.Code,
    RedirectUris = { "https://app.example.com/signin-oidc" },
    AllowedScopes = { "openid", "profile", "api1" }
}
```
In the ASP.NET Core OIDC handler, set `ClientSecret = "correct-secret"`. You can log `OnAuthorizationCodeReceived` or `OnRemoteFailure` to see what the handler is sending.
