# Shop Owner Module Index Migration

Generalizing `Bill` to support both residential flats (`flat`) and commercial shops (`shop`) requires replacing the existing non-partial unique index on `(society, flat, billingYear, billingMonth)` with a partial unique index scoped to `flat: { $type: 'objectId' }`, plus a parallel partial unique index `one_bill_per_shop_cycle` scoped to `shop: { $type: 'objectId' }`.

Without this migration, inserting two shop bills in the same `(society, billingYear, billingMonth)` with `flat: null` fails with a duplicate key error (`E11000`) on `society_1_flat_1_billingYear_1_billingMonth_1`.

This migration is opt-in, does not read `backend/.env`, does not modify documents, and must **not** be run without a verified backup and explicit approval.

## Preflight & Execution

Supply `MONGODB_URI` and `MONGODB_DB_NAME` in the operator process environment and run from `backend/`:

```sh
MONGODB_URI="$MONGODB_URI" MONGODB_DB_NAME="$MONGODB_DB_NAME" \
node scripts/migrateShopModuleIndexes.js --confirm-shop-module-index-migration
```

The script:
1. Checks for duplicate `(society, shopNumber)` shops, duplicate `(society, shop)` links in `memberships.shops` and `shopprofiles.shops`, bills missing both `flat` and `shop`, duplicate `(society, flat/shop, billingYear, billingMonth)` bills, and duplicate `(provider, eventId)` payment webhook events.
2. Creates and verifies `one_bill_per_flat_cycle` (`partialFilterExpression: { flat: { $type: 'objectId' } }`) **before** dropping only `society_1_flat_1_billingYear_1_billingMonth_1`.
3. Creates missing schema indexes for `Bill`, `Payment`, `PaymentWebhookEvent`, `Receipt`, `Membership`, `Shop`, and `ShopProfile`.
4. Afterwards, run `node scripts/verifyIndexes.js` to confirm full index compliance.
