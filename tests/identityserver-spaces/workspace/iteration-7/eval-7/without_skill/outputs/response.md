# Deleting and restoring a space

**What happens to the data**
- Deleting a space typically makes it inactive first (a soft delete). Requests to its URL return 404. Tokens and sessions stop working because discovery, JWKS and grants are no longer served.
- The space's partitioned data stays in the store until it's purged: clients, resources, persisted grants, sessions, signing keys and Data Protection keys. During that window, **restore** reactivates the space with the same ID, name and issuer. Already-issued tokens may validate again if their keys and grants weren't purged and haven't expired.
- After a hard delete or purge, the data is gone and a restore isn't possible. Recreating a space with the same name gives a **new** space: new keys, no clients. Old tokens and cookies will never work there.
- Data outside Spaces (user DB, logs, caches, backups) isn't deleted automatically. Handle it yourself to meet GDPR erasure requests, and flush caches.

**Process recommendations**
- Confirm the retention window with the customer. Back up before a hard delete.
- Don't reuse a deleted tenant's name for another customer while the old data could still be restored.

**Who should be allowed**
- Only platform or operator admins, through a privileged management API or UI. Never tenant admins themselves, and never from a request scoped to the space being deleted.
- Require strong authentication (MFA), authorization policies, ideally four-eyes approval for hard deletes, and a full audit log (who, when, which space, reason).
