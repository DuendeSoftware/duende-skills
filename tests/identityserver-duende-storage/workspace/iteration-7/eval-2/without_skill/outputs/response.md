# Is Duende Storage replacing EF Core?

As far as I know, **no**: there is no announced removal of the Entity Framework Core stores (`AddConfigurationStore` / `AddOperationalStore`). They are still supported, documented and widely used. A newer storage option from Duende is an *alternative*, not a forced replacement.

**Recommendation: don't migrate just because something new exists.** If your EF Core setup works, stay on it. Consider moving only if:
- you need features that exist only in the new storage, such as admin APIs, extensibility or schema features
- you want fewer EF migrations to maintain, or you need a database EF doesn't support well
- Duende announces a deprecation timeline (check the release notes and docs)

If you do evaluate it, run a proof of concept in a non-production environment first. Plan the data migration for clients and resources, and plan how to handle grants and sessions: they can be re-created, or you can accept that users sign in again. Keep both versions able to roll back.
