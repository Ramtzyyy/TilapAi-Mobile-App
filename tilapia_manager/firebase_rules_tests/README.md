# Firebase Rules Tests

This folder contains automated Firestore security rules tests.

## Run locally

1. Open a terminal in `tilapia_manager/firebase_rules_tests`.
2. Install dependencies:
   - `npm install`
3. Run the rules tests:
   - `npm run test:rules`

The script uses `firebase emulators:exec` and runs tests against the Firestore emulator.

## Coverage

- Unauthenticated access denied.
- Owner access allowed for `users/{uid}`.
- Cross-user access denied.
- Nested owner access validated for:
  - `users/{uid}/ponds/{pondId}`
  - `users/{uid}/ponds/{pondId}/scans/{scanId}`
  - `users/{uid}/ponds/{pondId}/harvests/{harvestId}`
