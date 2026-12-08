# 401s from BFF APIs despite being logged in

Since `/bff/user` works, the session cookie is fine. The most likely cause is the **missing anti-forgery header**: every BFF API endpoint (`.AsBffApiEndpoint()`, `[BffApi]`, `MapRemoteBffApiEndpoint`, YARP routes with `UseAntiforgeryCheck`, frontend remote APIs) requires `X-CSRF: 1`. Without it BFF returns **401**. (The value only has to match `AntiForgeryHeaderValue`, default `"1"`; header name default `X-CSRF`.)

Other things to check:
- Cookies not sent: if the SPA is on another origin, use `credentials: 'include'` and a CORS policy with `AllowCredentials()` (same-origin is default and recommended).
- Session/access token actually expired → redirect to login.
- Remote API: token missing because `offline_access`/`SaveTokens` not set.

## Correct fetch pattern

```javascript
async function bffFetch(url, options = {}) {
  const response = await fetch(url, {
    ...options,
    credentials: 'same-origin',          // 'include' only if cross-origin
    headers: {
      'X-CSRF': '1',
      ...options.headers,
    },
  });

  if (response.status === 401) {
    // session really expired -> browser navigation to login
    window.location.href = `/bff/login?returnUrl=${encodeURIComponent(window.location.pathname)}`;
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

Centralize this wrapper (or an axios interceptor setting `X-CSRF: 1`) so no call site forgets it. Don't use fetch for `/bff/login` / `/bff/logout` — those are browser navigations.
