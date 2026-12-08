# Replacing IAuthorizationParametersMessageStore

In v8, `IAuthorizationParametersMessageStore` (and the `AddAuthorizationParametersMessageStore` helper) is removed. The standards-based replacement for large or sensitive authorize requests is **Pushed Authorization Requests (PAR, RFC 9126)**, which IdentityServer supports out of the box.

## How it works
The client POSTs the authorize parameters to `/connect/par` over the back channel. IdentityServer stores them (in the operational store, `PushedAuthorizationRequests` table) and returns a `request_uri`. The browser is then redirected with only `client_id` and `request_uri`, so the URL stays short.

## Server
```csharp
builder.Services.AddIdentityServer(o =>
{
    o.Endpoints.EnablePushedAuthorizationEndpoint = true; // default true
    // o.PushedAuthorization.Required = true; // enforce globally
})
.AddOperationalStore(...); // persists PAR requests (run migrations)
```
Per client: `RequirePushedAuthorization = true`.

## Client (ASP.NET Core .NET 9+)
```csharp
.AddOpenIdConnect(o => { o.PushedAuthorizationBehavior = PushedAuthorizationBehavior.Require; });
```
For older versions, use Duende's PAR sample or `Duende.AccessTokenManagement`.

## Migration
1. Remove your custom store implementation and its registration.
2. Turn on PAR on the server and the clients.
3. Make sure the operational store tables exist (run the migrations).
4. Clean up any persistence you had for the old message store.
