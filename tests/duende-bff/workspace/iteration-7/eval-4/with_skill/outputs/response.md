# Why your API calls get 401 while `/bff/user` works

## Most likely cause: the `X-CSRF` header is missing

BFF protects every API endpoint (`.AsBffApiEndpoint()`, `[BffApi]`, `MapRemoteBffApiEndpoint`, and frontend remote APIs) with an anti-forgery check. The request **must carry the custom header `X-CSRF: 1`**, otherwise BFF returns **401**, even when the session cookie is valid. A custom header forces a CORS preflight for cross-origin requests, and that is what blocks CSRF.

Since 4.0.4, 4.1.3, 4.2.1 and 4.3.1, frontend remote APIs (`AddRemoteApi`) enforce this too. So a frontend that "used to work" can start getting 401 after a patch upgrade.

Other things to check:
- **Cookies not sent:** same-origin `fetch` sends cookies by default. If the SPA runs on a different origin, you need `credentials: 'include'` and a CORS policy with `AllowCredentials()`. The better fix is to serve the SPA from the BFF's origin.
- **Expired session or access token:** without `offline_access`, the access token can't be refreshed, and remote APIs fail once it expires.
- **Middleware order:** `UseRouting()` → `UseAuthentication()` → `UseBff()` → `UseAuthorization()`.

## Correct fetch pattern

```javascript
// bffFetch.js: one wrapper for all BFF calls
export async function bffFetch(url, options = {}) {
  const response = await fetch(url, {
    ...options,
    credentials: 'same-origin',      // default; use 'include' only if cross-origin
    headers: {
      'X-CSRF': '1',                 // required anti-forgery header
      ...options.headers,
    },
  });

  if (response.status === 401) {
    // Session really expired → full-page navigation to login
    window.location.href =
      `/bff/login?returnUrl=${encodeURIComponent(window.location.pathname)}`;
    return;
  }
  return response;
}

// usage
const orders = await bffFetch('/api/orders').then(r => r.json());

await bffFetch('/api/orders', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ productId: 42 }),
});
```

```javascript
// ❌ What they're probably doing: no X-CSRF header → 401
fetch('/api/orders');
```

Login and logout must be browser navigations (`window.location.href = '/bff/login'`, and `/bff/logout?sid=...`), not `fetch` calls.
