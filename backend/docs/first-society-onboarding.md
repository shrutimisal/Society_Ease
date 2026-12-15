# First-society resident and shop onboarding

## What is reused

The existing bcrypt password hashing, short-lived JWT access tokens, auth
rate-limiter, bearer-token middleware, society-scoped membership checks, audit
log model, MongoDB transactions, Flutter secure token storage, and session
restoration remain in use. Existing email login remains available for
compatibility.

The new resident/shop flow has no user-selected society, wing, flat, shop, area,
parking, or committee role. A platform administrator preloads a society (with a
single society-level activation code stored only as a SHA-256 hash), flats,
shops, and `ResidentProfile` / `ShopProfile` records. Registration claims
exactly one assigned profile, validates the society activation code and
`activationCodeEnabled` flag atomically, creates an active membership with the
preassigned role(s), and returns the authenticated session. Username login does
not ask for the activation code again.

Contact information is stored as supplied by the authorized administrator.
There is no SMS/email OTP provider; the app explicitly says that contact details
are not verified and does not claim verification.

## Developer-side onboarding CLI

The CLI is a local backend operation; there is no Flutter import screen. Run
commands from `backend/`. It loads `backend/.env` without printing its values.
Configure `MONGODB_URI`, `MONGODB_DB_NAME=test`,
`RESIDENT_ONBOARDING_ENABLED=true`, `PLATFORM_ADMIN_USER_ID`, and
`PLATFORM_ADMIN_USER_IDS`. The selected active user ID must be in the
allowlist. The CLI confirms the target is `test` and connects with automatic
index creation and collection creation disabled. It cannot run until onboarding
has been enabled after the approved index migration.

Create a small society JSON file, for example:

```json
{
  "name": "Example Society",
  "code": "ABC",
  "wings": ["A"],
  "address": "1 Example Road",
  "city": "Pune",
  "state": "Maharashtra",
  "pincode": "411001",
  "activationCode": "SE-7K9P-X4QM"
}
```

When `activationCode` is supplied in society creation, the backend stores only
its SHA-256 `activationCodeHash` and enables `activationCodeEnabled` (unless
explicitly set to `false`). No plaintext activation code is stored or logged.

For resident records, use either CSV or a JSON array. `residentName` is the
designated account holder; `ownerName` is optional owner information. Society,
wing, and flat assignments are never requested during resident activation.

CSV header and sample:

```csv
wing,flatNumber,residentName,ownerName,areaSqFt,flatType,parkingNumber,parkingDetails,role,contactEmail,contactPhone
A,101,Anaya Shah,Anaya Shah,850,2BHK,P-A-101,Basement bay 101,Resident,anaya@example.test,+91 98200 01001
```

Equivalent JSON record:

```json
[
  {
    "wing": "A",
    "flatNumber": "101",
    "residentName": "Anaya Shah",
    "ownerName": "Anaya Shah",
    "areaSqFt": 850,
    "flatType": "2BHK",
    "parkingNumber": "P-A-101",
    "parkingDetails": "Basement bay 101",
    "role": "Resident",
    "contactEmail": "anaya@example.test",
    "contactPhone": "+91 98200 01001"
  }
]
```

The required CSV fields are `wing`, `flatNumber`, `residentName`, and
`areaSqFt`; area must be a positive number so the flat can be billed. The
optional fields are `role`, `ownerName`, `flatType`,
`parkingNumber`, `parkingDetails`, `contactEmail`, and `contactPhone`. Role
accepts `Resident`, `Treasurer`, or `Secretary`; it defaults to `Resident`.
The CLI validates JSON records through the same parser and import service as
CSV, so the record fields and validation rules are identical.

Keep the onboarding input files in a private local directory:

```sh
mkdir -p "$HOME/Library/Application Support/SocietyEase/private"
chmod 700 "$HOME/Library/Application Support/SocietyEase/private"
```

Create the society using the existing admin service:

```sh
npm run onboard -- create-society \
  --input "$HOME/Library/Application Support/SocietyEase/private/society.json" \
  --confirm-database test
```

To configure, rotate, enable, or disable the single society-level activation
code later without placing plaintext codes in shell flags:

```sh
npm run onboard -- set-activation-code \
  --society-id <societyId> \
  --input "$HOME/Library/Application Support/SocietyEase/private/activation-code.json" \
  --confirm-database test

npm run onboard -- set-activation-code \
  --society-id <societyId> \
  --disable \
  --confirm-database test
```

Copy the printed `societyId`, prepare the completed flat/resident records as
CSV or JSON, then validate them. For JSON records, use `--json <json-path>`
instead of `--csv`.
Validation reads the society, existing flats, and existing
committee assignments without writing records:

```sh
npm run onboard -- validate \
  --society-id <societyId> \
  --csv "$HOME/Library/Application Support/SocietyEase/private/flats.csv" \
  --confirm-database test
```

The JSON equivalent is:

```sh
npm run onboard -- validate \
  --society-id <societyId> \
  --json "$HOME/Library/Application Support/SocietyEase/private/flats.json" \
  --confirm-database test
```

After reviewing validation errors and warnings, create the flats and resident
profiles:

```sh
npm run onboard -- import \
  --society-id <societyId> \
  --csv "$HOME/Library/Application Support/SocietyEase/private/flats.csv" \
  --confirm-database test
```

Replace `--csv ...flats.csv` with `--json ...flats.json` to import JSON records.
The CLI creates `Flat` and `ResidentProfile` records; `User` and active
`Membership` records are created only after the resident activates the assigned
account using their preloaded username and the society-level activation code.
If duplicate Treasurer or Secretary assignments are reported, this command
does not import. Review the warnings and rerun with
`--confirm-committee-role-warnings` only if those assignments are intentional.
The CLI revalidates before saving.

The CLI uses the existing society, import, validation, username, audit, and
transaction services. It does not import `.xlsx` files directly; export the
template to CSV or JSON first.

## Platform administrator access

The `/api/v1/admin` routes require a normal authenticated, active User account
whose ID is listed in the deployment's `PLATFORM_ADMIN_USER_IDS` environment
variable (comma-separated MongoDB user IDs). This allowlist is separate from
society membership roles; a society Admin, Treasurer, or Secretary is not a
platform administrator by virtue of their society role.

Use an existing, trusted platform account for bootstrap, then configure its ID
through deployment secrets/configuration. Do not make a society role or
client-supplied field grant platform access. Leave the variable unset when no
platform administrator should have access.

## Admin API workflow

All routes below require a platform-admin bearer token.

1. `POST /api/v1/admin/societies` creates a society and configures wings.
   Required JSON: `name`, `code`, `wings`, `address`, `city`, `state`, and
   `pincode`. `code` is 2-12 alphanumeric characters; wings must be unique.
   `PATCH /api/v1/admin/societies/:societyId/activation-code` configures,
   rotates, disables (`{ "activationCodeEnabled": false }`), or re-enables the
   single society-level activation code (hashing plaintext input immediately and
   never returning hashes or plaintext codes).
2. Prepare a CSV with required columns
   `wing,flatNumber,residentName,areaSqFt`. Optional columns:
   `role,ownerName,flatType,parkingNumber,parkingDetails,contactEmail,contactPhone`.
   `role` accepts `Resident`,
   `Treasurer`, or `Secretary` and defaults to `Resident` when omitted.
3. `POST /api/v1/admin/societies/:societyId/flats/import/validate` with
   `{ "csv": "<CSV text>" }` validates headers, roles, configured wings,
   duplicate flats, measurements, and contact formats. Review returned errors,
   candidate roles, and committee
   role warnings. It warns if the import would result in multiple Treasurers or
   Secretaries, including assignments already present in this society. No
   records are saved by this endpoint.
4. `POST /api/v1/admin/societies/:societyId/flats/import` submits the same CSV.
   The backend repeats validation and imports all flats/profiles in a
   transaction, or imports none. If committee-role warnings are returned, the
   first request returns `409` without saving; after reviewing them, explicitly
   confirm with
   `{ "csv": "<CSV text>", "confirmCommitteeRoleWarnings": true }`. Imported
   role assignments are stored on the profile until activation, when they are
   applied to that society's Membership. Each row gets an assigned username based on
   `WING-FLATNUMBER-SOCIETYCODE` (spaces/punctuation normalize to hyphens);
   suffixes are used if a username is already occupied.
5. `GET /api/v1/admin/societies/:societyId/resident-accounts` shows usernames,
   flat/account status, membership status, roles, and activation time. It
   never returns activation code hashes or plaintext activation codes.
6. `PATCH /api/v1/admin/societies/:societyId/resident-accounts/:profileId/username`
   with `{ "username": "A-101-ABC" }` corrects a username and updates its linked
   User account in a transaction.

The Flutter registration form asks only for assigned username, society
activation code, password, and password confirmation. Successful registration
activates the resident or shop-owner membership in one MongoDB transaction.
Invalid username/code combinations use a generic response. Login takes
username/password; legacy email/password login remains supported.

## Role behavior

Resident access is always included when a membership receives Treasurer or
Secretary roles. Import role assignment is restricted to `Resident`,
`Treasurer`, and `Secretary`; it is performed only by platform-admin routes.
Treasurer and Secretary assignments are scoped to the imported society. The
backend warns and requires explicit confirmation when the import would produce
multiple assignments of either committee role. Authorized society Admins may
also assign a list of roles through the existing membership update endpoint;
role checks evaluate the server-side membership role set. The authenticated
Flutter dashboard menu only offers roles returned for that user's active
membership. Client selection never grants a role. Platform administration
remains environment-allowlisted and separate.

The existing Treasurer self-verification guard remains in effect.

Maintenance bills are generated for every flat. The flat owner is responsible
for maintenance even when a flat is rented or empty; bills are attached to the
flat rather than a separate owner billing-recipient account.

## Database migration and rollout

Application startup now defaults to both `autoIndex: false` and
`autoCreate: false`; no onboarding migration is run automatically. Resident
onboarding endpoints remain disabled unless
`RESIDENT_ONBOARDING_ENABLED=true` is set after the approved index migration.

The initial read-only inspection of the configured Atlas `test` database found
the existing unique `flats(society, wing, flatNumber)` index, a unique
non-sparse `users.email` index, and a unique `memberships(user, society)` index.
No `invitations` collection or model is used in the finalized architecture.

Proposed index changes:

- Convert the existing `users.email` unique index to sparse unique so users
  without email can register; preserve email uniqueness for supplied addresses.
- Add sparse unique indexes for `users.username` and `societies.code`.
- Add unique resident-profile indexes on `(society, flat)`, `username`, and
  linked `user` (partial on ObjectId values), plus its status lookup index.
- Add unique shop indexes on `(society, shopNumber)` and shop-profile indexes on
  `(society, shops)` (partial on ObjectId values), `username`, linked `user`
  (partial on ObjectId values), and `(society, status, username)`.
- Add unique partial membership indexes on `(society, flat)` for ObjectId flat
  references and `(society, shops)` for ObjectId shop references.
- Retain the existing unique flat identity and membership `(user, society)`
  indexes.
- Preserve the existing Bill, Payment, PaymentWebhookEvent, Receipt, and
  AuditLog indexes defined by their Mongoose models; verify them against the
  target database before enabling onboarding.

The complete model index set is:

- Society: unique sparse `code`.
- Flat: unique `(society, wing, flatNumber)`.
- Shop: unique `(society, shopNumber)`, `(society, isActive, shopNumber)`.
- User: unique sparse `email` and unique sparse `username`.
- ResidentProfile: unique `(society, flat)`, unique `username`, unique
  ObjectId `user` (partial), and `(society, status, username)`.
- ShopProfile: unique `(society, shops)` for ObjectId shop references, unique
  `username`, unique ObjectId `user` (partial), and `(society, status, username)`.
- Membership: unique `(user, society)`, unique `(society, flat)` for ObjectId
  flat references, unique `(society, shops)` for ObjectId shop references, plus
  `(society, status, role)`, `(flat, status)`, and `(shops, status)`.
- Bill: unique `(society, billNumber)`, partial unique `(society, flat,
  billingYear, billingMonth)`, partial unique `(society, shop, billingYear,
  billingMonth)`, `(society, status, dueDate)`, `(society, unitType, billingYear,
  billingMonth)`, `(flat, status, billingYear, billingMonth)`, and `(shop,
  status, billingYear, billingMonth)`.
- Payment: partial unique indexes for completed `bill`, active/completed
  offline `(society, transactionReference)`, non-null `gatewayOrderId`, non-null
  `gatewayPaymentId`, online initiated `bill`; query indexes on society, flat,
  shop, unitType, and payer histories.
- PaymentWebhookEvent: unique `(provider, eventId)`, `(status, createdAt)`, and
  `(status, processingStartedAt)`.
- Receipt: unique `(society, receiptNumber)`, unique `(bill, payment,
  chargeType)`, `(payment)`, and chronology indexes across flat/shop/unitType.
- AuditLog: `(society, createdAt)`, `(society, entityType, createdAt)`,
  `(society, actor, createdAt)`, and `(entityType, entityId)`.

The reviewed rollout must also reconcile historical Society records with the
required unique code and historical flats with positive `areaSqFt`. Do not
invent codes or areas; use owner-approved source records. Existing flat/profile
residence-state properties are removed by the separate guarded cleanup below.

Before an operator runs either migration:

1. Take a verified backup and pause account/profile onboarding writes.
2. Re-run the read-only duplicate/index inspection against the intended `test`
   database. The migration script repeats duplicate checks and prints no
   resident values.
3. Review all index changes and confirm the target DB is `test`. The script
   refuses to proceed unless `MONGODB_DB_NAME=test` and an explicit confirmation
   flag are provided. It never loads `.env`, drops unrelated indexes, or edits
   documents.
4. After explicit approval and before enabling onboarding, remove deprecated
   residence-state properties. This cleanup only changes fields in the
   `flats` and `residentprofiles` collections and reports counts, not resident
   data:

   ```sh
   MONGODB_DB_NAME=test node scripts/removeLegacyFlatState.js \
     --confirm-remove-legacy-flat-state
   ```

5. Run the index migration from `backend/` with the URI supplied through the
   operator's secure process environment:

   ```sh
   MONGODB_DB_NAME=test node scripts/migrateResidentOnboardingIndexes.js \
     --confirm-resident-onboarding-index-migration
   ```

6. Run the existing index verification and review the live index list. Only
   after both migrations and data checks are approved, set
   `RESIDENT_ONBOARDING_ENABLED=true` in deployment configuration. Do not use
   the generic `db:init-indexes` command as a substitute for the reviewed
   migration.

Do not run either migration until explicitly approved. No migration or live
import is part of this implementation. The import validator now requires a
positive area for every new flat; existing records without area must be
corrected from approved source data before the next billing cycle.

This implementation did not run the migration or connect to Atlas. MongoDB
transactions require a replica set or `mongos`, as provided by Atlas; local
standalone MongoDB cannot complete account activation/import transactions.

## First-society manual steps

1. Confirm the trusted platform administrator account and configure its user ID
   in `PLATFORM_ADMIN_USER_IDS`.
2. Approve and apply both reviewed migrations only after backup, duplicate
   review, and explicit database-owner approval.
3. Collect authorized society, wing, flat, resident/owner, area, type, parking,
   and optional contact data. Confirm the username conventions with the society.
4. Create the society with the CLI command above and retain its `societyId`.
5. Validate the CSV or JSON with the CLI; fix every reported error and review
   the resident records and committee-role warnings.
6. Import the reviewed records with the CLI. It creates the flats and profiles
   so users can activate their preloaded username with the society-level
   activation code. Inspect registration status through the admin API.
7. Distribute the assigned usernames and the society activation code through
   only authorized private channels. Do not paste codes into tickets, chat
   logs, or shared documents.
8. Have residents register on the app and confirm successful username/password
   login and the dashboard permissions matching their preassigned role. Later
   role changes remain separate authorized membership-management operations.
9. Verify suspension/revocation behavior and role permissions. Do not describe
   contact details as verified.

Backend unit/integration suites do not prove operation against the intended
Atlas data. No live migration, resident-data import, or physical Android test
was performed by this implementation.
