# Society Ease Flutter app

The app uses the authenticated backend by default. Login, session restoration,
membership selection, flat directory, dashboards, maintenance configuration,
bills, offline payment submission/verification and typed receipts use the
society-scoped `/api/v1` API. Protected society data is never replaced with
seeded demo data when the API is unavailable.

## Run with the Android emulator

```sh
cd frontend
flutter pub get
flutter run
```

Debug builds default to `http://10.0.2.2:5001/api/v1`, the Android emulator
address for a backend listening on the development host. For a physical device,
set `API_BASE_URL` to a host address reachable from the phone:

```sh
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:5001/api/v1
```

Use HTTPS for release builds:

```sh
flutter build apk --release --dart-define=API_BASE_URL=https://api.example.com/api/v1
```

## Development demo mode

The seeded Resident, Treasurer and Secretary prototype remains available in a
debug build only when explicitly enabled:

```sh
flutter run --dart-define=ENABLE_DEMO_MODE=true
```

This mode uses in-memory sample records and is not authentication. It is not
available in release builds.

## Payment and account limitations

Offline payment submissions are verified by the Treasurer; the backend derives
the amount from the bill and marks it paid only after approval. Online payment
completion and Razorpay Test Mode integration are implemented through the
backend-created order and server-side verification. Password reset is
unavailable because the backend has no secure reset endpoint. PDF receipt export
is also not included; receipts are viewable as digital details in the app.

Resident registration requires the preloaded assigned username, a unique
one-time invitation code, password, and password confirmation. The backend
activates the designated Resident membership only after validating and
consuming that invitation. Login uses username and password; legacy email login
continues to work for existing accounts. Contact details are preloaded where
available but are not verified; SMS/email OTP is not configured.

The first-society admin workflow and required database index migration are
documented in `backend/docs/first-society-onboarding.md`. No migration is run at
app startup. The separate receipt-index migration is also opt-in and requires
its own approved backup and database preflight.

## Validate

```sh
cd frontend
flutter analyze
flutter test
```
