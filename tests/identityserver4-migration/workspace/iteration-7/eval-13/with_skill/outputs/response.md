# Analyzing your IdentityServer4 setup before migrating

Yes. Duende provides a **Migration Analysis Tool** for this. Run it against your **running IdentityServer4 instance** before you change any code. (Duende also offers a free IdentityServer4 upgrade assessment if you'd like someone to go through it with you.)

## What it is
It's a single file, `MigrationAnalysisController.cs` ([docs](https://docs.duendesoftware.com/identityserver/upgrades/identityserver4-upgrade-analysis/)). You drop it into your existing IS4 project, and it needs no extra NuGet packages.

## How to use it
1. Download `MigrationAnalysisController.cs` and add it to the project, for example under `Controllers/`. Your `Startup` already calls `MapDefaultControllerRoute()`. Make sure `services.AddControllersWithViews()` (or `AddMvc`) is registered as well.
2. **Change the authorization check** in `Index()`. The placeholder only allows a user named `"scott"`. Replace it with your own admin check, because the report exposes configuration details.
3. Build, run, sign in, and go to **`/MigrationAnalysis`**.
4. The controller reads clients from in-memory configuration or from the EF Core stores automatically. You use EF (`AddConfigurationStore`), so this works without changes. If you had a custom `IClientStore`, you'd adjust the constructor.
5. Remove the controller once you're done.

## What the report tells you
| Area | Why it matters |
|---|---|
| **.NET runtime and IdentityServer4 version** | Tells you whether you need the v3 → v4 stage first (you're on 4.1.2 / netcoreapp3.1, so you go straight to Duende, and the framework jump is to `net10.0`) |
| **Client inventory**: interactive (authorization_code) vs. non-interactive (client_credentials) counts | Decides which **Duende license edition** you need |
| **Issuer URI** | Must stay **identical** after the migration, or tokens and client trust break. If it's inferred, set `IssuerUri` explicitly |
| **Signing credential**: store type and key ID | Your `AddDeveloperSigningCredential()` shows up here. Plan to keep the old key for validation while moving to automatic key management or a static certificate |
| **Data Protection**: application name and key repository type | Flags a missing or path-based application name (it changes between .NET versions, which breaks decryption of grants and cookies) and storage that is `(not set)` or ephemeral. Your Startup doesn't configure Data Protection, so expect this flag |
| **Authentication schemes** | Lists all handlers and flags third-party ones (WS-Fed, SAML2P, social) that need to be updated for the new ASP.NET Core version |

## Next steps after the report
Use it to plan these steps:
- Upgrade the framework and packages: `Duende.IdentityServer.EntityFramework` 8.1, EF Core 10.
- Change the namespaces.
- Switch to minimal hosting and `AddEntityFrameworkConfigurationStore`/`AddEntityFrameworkOperationalStore`.
- Configure the license key.
- Fix the issuer, the signing keys and Data Protection.
- Add EF migrations for both contexts.
- Update the UI.
