# FallbackToDefault = true? Usually not.

A 404 for an unknown tenant path is the safe behavior. With a fallback to the default space:

- Typos or deleted/disabled tenants silently land in another tenant's space. Users could sign in to the wrong tenant, see its branding, and get tokens from its issuer.
- It breaks isolation and lets attackers probe arbitrary paths and get a working IdP.
- Clients end up pointed at a different issuer or discovery doc, which causes confusing failures that are hard to debug.
- Disabled or deleted spaces effectively become reachable again via the default.

Better options:
- Keep the 404 (or a friendly "unknown organization" page).
- Fix the actual cause: tenant not provisioned, wrong name or casing, middleware order, proxy path rewriting.
- If you need a landing page, serve it from a dedicated route instead of an IdP space.

Only use a fallback if you run a single-tenant-style deployment where the default space is meant to be the catch-all. Even then, do it deliberately and log it.
