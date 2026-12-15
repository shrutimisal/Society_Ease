# Receipt charge-type index migration

The receipt model now allows a combined bill payment to issue a separate
immutable `maintenance` receipt and, when applicable, a `parking` receipt. The
unique key is `(bill, payment, chargeType)`. Any obsolete single-field or
subset unique indexes on `bill`, `payment`, or `(bill, payment)` must be
removed after the compound unique index exists, while preserving non-unique
`{ payment: 1 }` lookup performance.

This migration is deliberately opt-in and does not load `backend/.env`, alter
receipt documents, or run as part of application startup. **Do not run it
against production until a backup is available and the preflight is approved.**

Existing receipts have no charge type and may combine parking with maintenance.
The script preserves those append-only records without trying to infer or write
a charge type; the API exposes them as `legacy_combined`. Existing unique
indexes ensure at most one untyped receipt for each bill/payment pair, so the
compound index can be created without changing historical documents. Do not
edit or split append-only receipts in place.

After a backup and preflight, set `MONGODB_URI` and `MONGODB_DB_NAME`
explicitly in the operator's process environment and run from `backend/`:

```sh
MONGODB_URI="$MONGODB_URI" MONGODB_DB_NAME="$MONGODB_DB_NAME" \
node scripts/migrateReceiptChargeTypeIndex.js --confirm-receipt-index-migration
```

The script uses `autoIndex: false` and `autoCreate: false`, checks
`MONGODB_URI` / `MONGODB_DB_NAME` consistency, verifies existing charge types
and duplicate `(bill, payment, chargeType)` groups before changing indexes,
creates and verifies `bill_payment_charge_type_unique`
(`{ bill: 1, payment: 1, chargeType: 1 }`) **before** dropping conflicting
unique subset indexes (`{ bill: 1 }`, `{ payment: 1 }`, `{ bill: 1, payment: 1 }`),
and then ensures the remaining `Receipt` schema indexes (including non-unique
`{ payment: 1 }`) without modifying any receipt documents. Review the database
index list with `node scripts/verifyIndexes.js` after completion. This
implementation task does not run this script or connect to a database.
