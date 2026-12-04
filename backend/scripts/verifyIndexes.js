/**
 * Safe, non-destructive MongoDB index verification and initialization script.
 *
 * Usage:
 *   node scripts/verifyIndexes.js          # Read-only verification & diff report
 *   node scripts/verifyIndexes.js --init   # Non-destructive createIndexes() + verification
 *
 * Never drops existing indexes or modifies data, and never runs syncIndexes() automatically.
 */

require('dotenv').config();

const mongoose = require('mongoose');
const connectDB = require('../src/config/database');

const Society = require('../src/modules/societies/society.model');
const User = require('../src/modules/users/user.model');
const Flat = require('../src/modules/flats/flat.model');
const Membership = require('../src/modules/memberships/membership.model');
const Bill = require('../src/modules/bills/bill.model');
const Payment = require('../src/modules/payments/payment.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const AuditLog = require('../src/modules/audit/auditLog.model');

const MODELS = [
  Society,
  User,
  Flat,
  Membership,
  Bill,
  Payment,
  Receipt,
  AuditLog,
];

const shouldInit = process.argv.includes('--init');

const run = async () => {
  try {
    // Connect with autoIndex: false so connecting alone never mutates DB state
    await connectDB({
      exitOnFailure: false,
      autoIndex: false,
      serverSelectionTimeoutMS: 10000,
    });

    const db = mongoose.connection.db;
    const collections = await db.listCollections().toArray();
    const existingCollectionNames = new Set(collections.map((c) => c.name));

    console.log(
      `\nMode: ${shouldInit ? 'NON-DESTRUCTIVE INITIALIZE (--init) + VERIFY' : 'READ-ONLY VERIFICATION'}`
    );
    console.log(
      `Existing collections (${collections.length}): ${collections.map((c) => c.name).join(', ') || '(none)'}\n`
    );

    let missingCount = 0;

    for (const Model of MODELS) {
      const collectionName = Model.collection.collectionName;

      if (shouldInit) {
        await Model.createIndexes();
      }

      const collectionExists =
        shouldInit || existingCollectionNames.has(collectionName);

      if (!collectionExists) {
        const declared = Model.schema.indexes();
        missingCount += declared.length;
        console.log(
          `[MISSING COLLECTION] ${Model.modelName} (${collectionName}) — ${declared.length} declared schema index(es) not yet created.`
        );
        continue;
      }

      const liveIndexes = await Model.collection.indexes();
      const diff = await Model.diffIndexes();

      missingCount += diff.toCreate.length;

      console.log(`[MODEL] ${Model.modelName} (${collectionName})`);
      console.log(`  Live indexes (${liveIndexes.length}):`);
      for (const idx of liveIndexes) {
        const flags = [
          idx.unique ? 'unique' : null,
          idx.partialFilterExpression
            ? `partial=${JSON.stringify(idx.partialFilterExpression)}`
            : null,
        ]
          .filter(Boolean)
          .join(', ');
        console.log(
          `    - ${idx.name}: ${JSON.stringify(idx.key)}${flags ? ` [${flags}]` : ''}`
        );
      }

      if (diff.toCreate.length > 0) {
        console.log(
          `  Missing in MongoDB (${diff.toCreate.length}): ${JSON.stringify(diff.toCreate)}`
        );
      }
      if (diff.toDrop.length > 0) {
        console.log(
          `  Extra in MongoDB not in schema (${diff.toDrop.length}, preserved): ${JSON.stringify(diff.toDrop)}`
        );
      }
      if (diff.toCreate.length === 0) {
        console.log('  Status: All schema indexes are present in MongoDB.');
      }
      console.log('');
    }

    if (missingCount > 0 && !shouldInit) {
      console.log(
        `Verification finished: ${missingCount} schema index(es) missing in MongoDB. Run with --init to create them non-destructively.`
      );
      process.exitCode = 2;
    } else {
      console.log('Verification finished successfully.');
    }
  } catch (error) {
    console.error('\nIndex verification aborted:', error.message);
    console.error(
      'Ensure your current machine IP is allowlisted in MongoDB Atlas Network Access (never 0.0.0.0/0) and TLS connectivity is available.'
    );
    process.exitCode = 1;
  } finally {
    if (mongoose.connection.readyState !== 0) {
      await mongoose.disconnect();
    }
  }
};

run();
