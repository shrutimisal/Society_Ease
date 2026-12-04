/**
 * Explicit, guarded migration from one-receipt-per-bill/payment indexes to
 * one receipt per (bill, payment, chargeType).
 *
 * This script never reads .env, changes receipt documents, or runs implicitly.
 * See docs/receipt-index-migration.md before any operator runs it.
 */
const mongoose = require('mongoose');

const hasConfirmation = process.argv.includes('--confirm-receipt-index-migration');
if (!hasConfirmation) {
  console.error(
    'Refusing to run without --confirm-receipt-index-migration. See docs/receipt-index-migration.md.'
  );
  process.exitCode = 2;
} else if (!process.env.MONGODB_URI) {
  console.error('MONGODB_URI must be provided explicitly in the process environment.');
  process.exitCode = 2;
} else {
  const migrate = async () => {
    try {
      await mongoose.connect(process.env.MONGODB_URI, {
        autoIndex: false,
        serverSelectionTimeoutMS: 10000,
      });
      const collection = mongoose.connection.collection('receipts');
      const invalidChargeType = await collection.countDocuments({
        chargeType: {
          $exists: true,
          $ne: null,
          $nin: ['maintenance', 'parking'],
        },
      });
      if (invalidChargeType > 0) {
        throw new Error(
          `${invalidChargeType} receipt(s) have an unsupported chargeType; no changes were made`
        );
      }

      const duplicates = await collection
        .aggregate([
          {
            $group: {
              _id: {
                bill: '$bill',
                payment: '$payment',
                chargeType: '$chargeType',
              },
              count: { $sum: 1 },
            },
          },
          { $match: { count: { $gt: 1 } } },
          { $limit: 1 },
        ])
        .toArray();
      if (duplicates.length) {
        throw new Error(
          'Duplicate (bill, payment, chargeType) receipt groups exist; no changes were made'
        );
      }

      const indexes = await collection.indexes();
      const target = indexes.find(
        (index) =>
          index.key?.bill === 1 &&
          index.key?.payment === 1 &&
          index.key?.chargeType === 1 &&
          Object.keys(index.key).length === 3
      );
      if (target && target.unique !== true) {
        throw new Error(
          `Existing index "${target.name}" has the target keys but is not unique; no changes were made`
        );
      }
      if (!target) {
        await collection.createIndex(
          { bill: 1, payment: 1, chargeType: 1 },
          { unique: true, name: 'bill_payment_charge_type_unique' }
        );
      }

      for (const field of ['bill', 'payment']) {
        for (const index of indexes) {
          if (
            index.unique === true &&
            index.key?.[field] === 1 &&
            Object.keys(index.key).length === 1
          ) {
            await collection.dropIndex(index.name);
            console.log(`Dropped obsolete unique index ${index.name}`);
          }
        }
      }
      console.log('Receipt charge-type index migration completed.');
    } finally {
      if (mongoose.connection.readyState !== 0) {
        await mongoose.disconnect();
      }
    }
  };

  migrate().catch((error) => {
    console.error(`Receipt index migration stopped: ${error.message}`);
    process.exitCode = 1;
  });
}
