# Why `fetch()` calls to BFF APIs return 401

`/bff/user` works, so the user does have a session. The 401 on your API calls is almost certainly one of these, in order of likelihood:

1. **The `X-CSRF: 1` header is missing.** BFF API endpoints (`AsBffApiEndpoint()`, remote API endpoints, YARP routes with the antiforgery check) reject requests that don't send this custom header, and they answer with **401**. The `/bff/user` call probably includes it already, for example through a shared helper, while the API calls don't. The header forces a CORS preflight for cross-site requests, which is how BFF protects against CSRF.
2. **The cookie isn't sent.** If the SPA is on a different origin or port than the BFF, `fetch` leaves cookies out by default. Add `credentials: "include"`. Better: serve the SPA from the same origin as the BFF, or use a dev-server proxy. The cookie is `SameSite=Strict` and `__Host-`, so cross-site requests won't carry it anyway.
3. **No access token for a remote API.** With `RequiredTokenType.User`, BFF returns 401 when it can't get or refresh the token, for example when there was no `offline_access` scope or the refresh token expired. Check the BFF logs.
4. **Path base or proxy issue.** The request goes somewhere other than the BFF host, such as straight to the API.

## Correct fetch pattern

```js
async function bffFetch(url, options = {}) {
  const res = await fetch(url, {
    ...options,
    credentials: "include",          // send the BFF session cookie (needed if not same-origin)
    headers: {
      "X-CSRF": "1",                 // required by BFF anti-forgery protection
      ...(options.body ? { "Content-Type": "application/json" } : {}),
      ...options.headers,
    },
  });

  if (res.status === 401) {
    // session expired or not logged in -> start login
    window.location.href = "/bff/login?returnUrl=" + encodeURIComponent(location.pathname);
    return;
  }
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return res.status === 204 ? null : res.json();
}

// usage
const orders = await bffFetch("/api/orders");
await bffFetch("/api/orders", { method: "POST", body: JSON.stringify({ productId: 1 }) });

// user info
const user = await fetch("/bff/user", { headers: { "X-CSRF": "1" }, credentials: "include" })
  .then(r => (r.ok ? r.json() : null));
```

If you use axios, set it once: `axios.defaults.headers.common["X-CSRF"] = "1"; axios.defaults.withCredentials = true;`.
