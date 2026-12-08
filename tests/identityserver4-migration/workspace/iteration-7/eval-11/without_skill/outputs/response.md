# IdentityServer3 → Duende IdentityServer

Not directly. Guides for migrating IdentityServer4 to Duende assume you're already on ASP.NET Core. IdentityServer3 is a different codebase: .NET Framework, OWIN/Katana, different configuration model (`IdentityServerOptions`, `Factory`, `Scope` with `ScopeType`), different extensibility (`IUserService` instead of `IProfileService`/ASP.NET Identity), and a different EF schema (IdentityServer3.EntityFramework).

Duende IdentityServer only runs on modern .NET (ASP.NET Core, .NET 8+). There's no in-place upgrade path; it's effectively a rewrite of the host.

## Recommended approach
1. **New ASP.NET Core project** (.NET 8) with Duende IdentityServer (`dotnet new isempty`/`isui` templates).
2. **Port configuration**:
   - IS3 `Scope` (Identity) → `IdentityResource`; IS3 `Scope` (Resource) → `ApiScope` (+ `ApiResource` if you need audiences).
   - Clients: map `Flow` → `AllowedGrantTypes` (Implicit→ prefer Code+PKCE; Hybrid→Code), redirect URIs, secrets (IS3 hashing is SHA256/512 – compatible format may need verifying), lifetimes.
3. **User store**: replace `IUserService` with ASP.NET Core Identity or your own store + `IProfileService` / `IResourceOwnerPasswordValidator`. Migrate password hashes (ASP.NET Identity v2 hashes from Identity 2.x are supported by ASP.NET Core Identity's `PasswordHasher` compatibility mode).
4. **UI**: rebuild login/consent/logout with Razor Pages (IS3 embedded views don't carry over).
5. **Data**: write a one-off migration from IS3 tables to Duende's schema, or re-seed config. Operational data (tokens, consents) usually just gets dropped — users sign in again.
6. **Signing key**: reuse the IS3 X.509 signing certificate (`AddSigningCredential(cert)`), or announce the new key via `AddValidationKey` to avoid breaking clients.
7. **Issuer/URLs**: keep the same issuer URI (set `IssuerUri` if IS3 used a custom one) and endpoints; IS3 often hosted under `/identity` or `/core` — use path base or routing to preserve it, otherwise update clients.
8. **Clients**: OWIN-based clients can keep working against the new server (it's standard OIDC/OAuth2), but test token formats/claims (e.g. `scope` claim array format, `aud`, reference tokens and introspection).
9. Run side by side and cut over, or migrate clients gradually.

Optionally, you could go IS3 → IS4 → Duende, but since IS4 is out of support, go straight to Duende. Duende also offers migration consulting/support if needed.
