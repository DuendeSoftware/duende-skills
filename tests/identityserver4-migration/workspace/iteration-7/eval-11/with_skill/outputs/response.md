# Can I use this guide to move from IdentityServer3 to Duende IdentityServer?

**No, not directly.** This guide only covers **IdentityServer4** (v3.x and v4.x) → Duende IdentityServer. It does not cover **IdentityServer3** (the Thinktecture `IdentityServer3` package on OWIN/Katana and .NET Framework).

IdentityServer3 is a fundamentally different product:
- **Hosting:** OWIN/Katana (`app.UseIdentityServer(new IdentityServerOptions { ... })` with `IdentityServerServiceFactory`) instead of ASP.NET Core middleware and DI
- **Runtime:** .NET Framework 4.x instead of .NET (Core). Duende v8 requires .NET 10.
- **API:** different configuration model, services, store interfaces, user service (`IUserService` vs. `IProfileService`/ASP.NET Identity), views/UI and EF schema

## The realistic path
1. **Re-platform to ASP.NET Core.** Create a new ASP.NET Core host. In practice it's usually better to go straight to a **new Duende IdentityServer project** (`dotnet new install Duende.Templates`, `dotnet new duende-is-ef` or `duende-is-aspid`) than to port to the old IdentityServer4 first. If you're tied to an IS4-based codebase, port to IS4 on ASP.NET Core first, then follow this guide.
2. **Map your configuration.** Re-create the clients, scopes and resources (IS3 `Scope` → `IdentityResource`/`ApiScope`/`ApiResource`). Write a one-off data migration from the IS3 EF database to the Duende ConfigurationDbContext. No automatic migration exists.
3. **Replace `IUserService`** with ASP.NET Core Identity or your own `IProfileService` and login UI, and move your user store and password hashes (you may need a custom password hasher for the legacy hashes).
4. **Keep continuity:** use the same issuer URI, and keep the old signing certificate (`AddSigningCredential`/`AddValidationKey`) so existing tokens and trust keep working during the cutover.
5. **External providers:** move the Katana middleware to the ASP.NET Core authentication handlers.
6. **Licensing:** configure a Duende license key.

Plan this as a rewrite of the host plus a configuration and data migration, not a package upgrade. Duende offers upgrade assessments and can help scope the work.
