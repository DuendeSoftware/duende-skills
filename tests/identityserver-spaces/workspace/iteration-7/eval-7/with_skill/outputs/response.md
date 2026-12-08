# Deleting and restoring a space

Spaces are managed through `ISpaceAdmin`. Removal happens in two stages: **delete**, which is soft and can be reversed, and **purge**, which is permanent.

## 1. Delete (soft)

```csharp
var result = await admin.DeleteAsync(spaceId, ct);
```
- The space stops resolving. Requests to its origin or path return 404, or go to the default space if `FallbackToDefault` is on, which is another reason to keep it off.
- **Data is kept.** The space's storage pool (clients, grants, sessions, keys, User Management users) is blocked but stays in the database.
- Its **match patterns and pool stay reserved**, so no other space can claim the same host or path in the meantime.
- Calling delete again on a space that is already deleted is safe.
- `ISpaceStore` caches spaces, so other nodes may keep serving the space for up to about 30 seconds.

If you only want to block a space temporarily, disabling it is usually the better choice:
```csharp
var cur = await admin.GetAsync(spaceId, ct);
var u = cur.Item.ToUpdate(); u.Enabled = false;
await admin.UpdateAsync(spaceId, u, cur.Version, ct);
```

## 2. Restore (undelete)

```csharp
var r = await admin.UndeleteAsync(spaceId, ct);
if (!r.IsSuccess) { /* eav_conflict, validation_failed, version_conflict */ }
```
- This restores the space and its match rules, and its data becomes reachable again exactly as it was. Refresh tokens and sessions that haven't expired yet can work again.
- It **can fail**, and the space then stays deleted, if a rule now conflicts with another space (`eav_conflict`), fails validation (`validation_failed`), or the version is stale (`version_conflict`). Resolve the conflict and retry.

## 3. Purge (permanent)

```csharp
var p = await admin.PurgeAsync(spaceId, ct);   // only works on a deleted space
```
- This permanently removes the space's pool in **every storage instance**, then the space record, and frees its match patterns. **It cannot be undone.**
- `purge_incomplete` means the record was kept so you can retry. Retry until it succeeds.
- Use purge for real deletion requests, such as a GDPR erasure request or a contract ending. Agree a retention window first, for example soft delete for 30 days and then purge. Take backups that follow your data retention policy.

## Who should be allowed to do this

Changes to spaces are **changes to a security boundary**:
- Allow it only from a trusted admin or provisioning path, never from tenant-facing endpoints. A tenant's own admins should not be able to delete, undelete or purge spaces, or change their match patterns.
- Require strong authentication and a narrowly scoped admin role. Purge should need a higher privilege than delete, ideally with two people approving.
- **Audit every operation**: who did it, when, which space, and the reason or ticket.
- Never accept a space ID from client input without an authorization check. Run these operations from one process to avoid races.
- Confirm the request really comes from an authorized contact at the customer before you delete anything.

Also remember: data outside the space pools is **not** removed by purge. That includes external caches, logs and telemetry, email systems, and a user database that doesn't use `IStorageFactory`. Clean those up separately.
