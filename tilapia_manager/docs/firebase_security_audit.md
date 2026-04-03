## Firebase Security Audit (April 1, 2026)

### Status
- Firestore rules file was not present in the repository.
- Storage rules file was not present in the repository.
- `firebase.json` did not reference rules for deployment.

### Implemented in this commit
- Added `firestore.rules` with owner-only access under `/users/{uid}` and nested pond data.
- Added `storage.rules` with owner-only access under `/users/{uid}/...`.
- Updated `firebase.json` to include:
  - `firestore.rules`
  - `storage.rules`

### Remaining mandatory steps before wider deployment
1. Deploy and verify rules in the target Firebase project:
   - `firebase deploy --only firestore:rules,storage`
2. Run emulator-based rules tests for expected allow/deny cases.
3. Ensure all client storage paths (if enabled later) use `/users/{uid}/...`.
4. Enable App Check for all production clients.
5. Review Firebase Authentication providers and disable unused providers.
6. Confirm no broad wildcard allow rules are active in console overrides.

### Suggested allow/deny test matrix
1. User A can read/write `/users/A` and nested `/ponds`, `/scans`, `/harvests`.
2. User A is denied read/write to `/users/B` and all nested paths.
3. Unauthenticated requests are denied everywhere.
4. User A can access `/users/A/...` storage objects and is denied for `/users/B/...`.
