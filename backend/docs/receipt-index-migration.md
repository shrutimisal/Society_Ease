# Receipt charge-type index migration

The receipt model now allows a combined bill payment to issue a separate
immutable `maintenance` receipt and, when applicable, a `parking` receipt. The
unique key is `(bill, payment, chargeType)`. The old single-field unique indexes
on `bill` and `payment` must be removed after the compound unique index exists.

This migration is deliberately opt-in and does not load `backend/.env`, alter
receipt documents, or run as part of application startup. **Do not run it
against production until a backup is available and the preflight is approved.**

Existing receipts have no charge type and may combine parking with maintenance.
The script preserves those append-only records without trying to infer or write
a charge type; the API exposes them as `legacy_combined`. The existing unique
indexes ensure at most one untyped receipt for each bill/payment pair, so the
compound index can be created without changing historical documents. Do not
edit or split append-only receipts in place.

After a backup and preflight, set `MONGODB_URI` explicitly in the operator's
process environment and run:

```sh
node scripts/migrateReceiptChargeTypeIndex.js --confirm-receipt-index-migration
```

The script uses `autoIndex: false`, verifies existing charge types and duplicate
groups before changing indexes, creates the compound unique index before
dropping only the two obsolete single-field unique indexes, and leaves all other
indexes and receipt documents untouched. Review the database index list after
completion. This implementation task does not run this script or connect to a
database.
