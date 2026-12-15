/**
 * Read-only MongoDB index verification with an optional guarded initializer.
 *
 * Usage:
 *   node scripts/verifyIndexes.js
 *   node scripts/verifyIndexes.js --init
 *
 * The initializer never drops indexes. It first audits every model, reports
 * option conflicts and unique-data preflight failures, and only then creates
 * exact missing schema indexes. It does not use syncIndexes().
 */

require('dotenv').config();

const mongoose = require('mongoose');
const connectDB = require('../src/config/database');
const ResidentProfile = require('../src/modules/residentProfiles/residentProfile.model');
const Society = require('../src/modules/societies/society.model');
const User = require('../src/modules/users/user.model');
const Flat = require('../src/modules/flats/flat.model');
const Shop = require('../src/modules/shops/shop.model');
const ShopProfile = require('../src/modules/shops/shopProfile.model');
const Membership = require('../src/modules/memberships/membership.model');
const Bill = require('../src/modules/bills/bill.model');
const Payment = require('../src/modules/payments/payment.model');
const PaymentWebhookEvent = require('../src/modules/payments/paymentWebhookEvent.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const AuditLog = require('../src/modules/audit/auditLog.model');
const {
  describeIndex,
  findDuplicateGroups,
  sameIndexDefinition,
  sameIndexKey,
  sameKeyParallelPartialIndex,
  optionDifferences,
} = require('./indexAuditUtils');

const MODELS = [
  Society,
  User,
  Flat,
  Shop,
  Membership,
  ResidentProfile,
  ShopProfile,
  Bill,
  Payment,
  PaymentWebhookEvent,
  Receipt,
  AuditLog,
];

const shouldInit = process.argv.includes('--init');

const schemaIndex = ([key, options = {}]) => ({ key, ...options });

const isUnique = (index) => index.unique === true;

const isConflictingUniqueSubset = (expectedIndex, liveIndex) => {
  if (!isUnique(expectedIndex) || !isUnique(liveIndex)) return false;
  const expectedKey = expectedIndex.key || {};
  const liveKey = liveIndex.key || {};
  const expectedFields = Object.keys(expectedKey);
  const liveFields = Object.keys(liveKey);
  return (
    liveFields.length > 0 &&
    liveFields.length < expectedFields.length &&
    liveFields.every((field) => expectedKey[field] === liveKey[field])
  );
};

const auditModel = async (Model, { existingCollectionNames }) => {
  const collectionName = Model.collection.collectionName;
  const expected = Model.schema.indexes().map(schemaIndex);
  if (!existingCollectionNames.has(collectionName)) {
    return {
      Model,
      collectionName,
      collectionMissing: true,
      liveIndexes: [],
      expected,
      missing: expected,
      optionMismatches: [],
      conflictingUniqueIndexes: [],
      extra: [],
      duplicatePreflight: [],
    };
  }

  const liveIndexes = await Model.collection.indexes();
  const matchedLiveNames = new Set();
  const missing = [];
  const optionMismatches = [];

  for (const expectedIndex of expected) {
    const exact = liveIndexes.find((live) => sameIndexDefinition(expectedIndex, live));
    if (exact) {
      matchedLiveNames.add(exact.name);
      continue;
    }

    const sameKey = liveIndexes.filter((live) => sameIndexKey(expectedIndex.key, live.key));
    const incompatible = sameKey.filter(
      (live) =>
        live.name === expectedIndex.name ||
        !sameKeyParallelPartialIndex(expectedIndex, live)
    );

    if (incompatible.length > 0) {
      incompatible.forEach((live) => matchedLiveNames.add(live.name));
      optionMismatches.push({
        expected: expectedIndex,
        existing: incompatible.map((live) => ({
          index: live,
          differences: optionDifferences(expectedIndex, live),
        })),
      });
    } else {
      missing.push(expectedIndex);
    }
  }

  const extra = liveIndexes.filter(
    (live) => live.name !== '_id_' && !matchedLiveNames.has(live.name)
  );
  const conflictingUniqueIndexes = [];
  for (const live of extra) {
    for (const expectedIndex of expected) {
      if (isConflictingUniqueSubset(expectedIndex, live)) {
        conflictingUniqueIndexes.push({
          index: live,
          conflictsWith: expectedIndex,
        });
      }
    }
  }
  const duplicatePreflight = [];
  for (const index of [...missing, ...optionMismatches.map((item) => item.expected)]) {
    if (!isUnique(index)) continue;
    duplicatePreflight.push({
      index,
      ...(await findDuplicateGroups(Model.collection, index)),
    });
  }

  return {
    Model,
    collectionName,
    collectionMissing: false,
    liveIndexes,
    expected,
    missing,
    optionMismatches,
    conflictingUniqueIndexes,
    extra,
    duplicatePreflight,
  };
};

const printReport = (report) => {
  console.log(`\n[MODEL] ${report.Model.modelName} (${report.collectionName})`);
  if (report.collectionMissing) {
    console.log('  Collection: MISSING; no creation attempted by this verifier.');
    console.log(`  Expected indexes: ${JSON.stringify(report.expected.map(describeIndex))}`);
    return;
  }

  console.log(`  Existing live indexes: ${JSON.stringify(report.liveIndexes.map(describeIndex))}`);
  console.log(`  Expected schema indexes: ${JSON.stringify(report.expected.map(describeIndex))}`);
  console.log(`  Missing indexes: ${JSON.stringify(report.missing.map(describeIndex))}`);
  console.log(
    `  Option mismatches: ${JSON.stringify(
      report.optionMismatches.map((item) => ({
        expected: describeIndex(item.expected),
        existing: item.existing.map(({ index, differences }) => ({
          index: describeIndex(index),
          differences,
        })),
      }))
    )}`
  );
  console.log(
    `  Conflicting unique indexes: ${JSON.stringify(
      (report.conflictingUniqueIndexes || []).map(({ index, conflictsWith }) => ({
        index: describeIndex(index),
        conflictsWith: describeIndex(conflictsWith),
      }))
    )}`
  );
  console.log(`  Extra live indexes (preserved): ${JSON.stringify(report.extra.map(describeIndex))}`);
  console.log(
    `  Unique-index duplicate preflight: ${JSON.stringify(
      report.duplicatePreflight.map(({ index, duplicateGroups, samples }) => ({
        index: describeIndex(index),
        duplicateGroups,
        sampleCounts: samples.map((sample) => sample.count),
        status: duplicateGroups === 0 ? 'PASS' : 'BLOCKED',
      }))
    )}`
  );
};

const collectBlockers = (reports, { allowMissingCollections = false } = {}) => {
  const blockers = [];
  for (const report of reports) {
    if (report.collectionMissing && !allowMissingCollections) {
      blockers.push(`${report.Model.modelName}: collection is missing`);
    }
    for (const mismatch of report.optionMismatches) {
      blockers.push(
        `${report.Model.modelName}: incompatible index options for ${JSON.stringify(mismatch.expected.key)}`
      );
    }
    for (const conflict of report.conflictingUniqueIndexes || []) {
      blockers.push(
        `${report.Model.modelName}: conflicting unique index ${conflict.index.name || JSON.stringify(conflict.index.key)} blocks ${conflict.conflictsWith.name || JSON.stringify(conflict.conflictsWith.key)}`
      );
    }
    for (const preflight of report.duplicatePreflight) {
      if (preflight.duplicateGroups > 0) {
        blockers.push(
          `${report.Model.modelName}: duplicate data for ${JSON.stringify(preflight.index.key)}`
        );
      }
    }
  }
  return blockers;
};

const createMissingIndexes = async (reports) => {
  for (const report of reports) {
    for (const index of report.missing) {
      const { key, ...options } = index;
      console.log(`Creating ${report.Model.modelName} index ${JSON.stringify(describeIndex(index))}`);
      await report.Model.collection.createIndex(key, options);
    }
  }
};

const run = async () => {
  try {
    await connectDB({
      exitOnFailure: false,
      autoIndex: false,
      serverSelectionTimeoutMS: 10000,
    });

    const db = mongoose.connection.db;
    const collections = await db.listCollections().toArray();
    const existingCollectionNames = new Set(collections.map((collection) => collection.name));
    const reports = [];

    for (const Model of MODELS) {
      reports.push(await auditModel(Model, { existingCollectionNames }));
    }
    reports.forEach(printReport);

    const blockers = collectBlockers(reports, {
      allowMissingCollections: shouldInit,
    });
    if (blockers.length > 0) {
      console.error(`\nMigration blocked; no indexes were created:\n- ${blockers.join('\n- ')}`);
      process.exitCode = 2;
      return;
    }

    const missingCount = reports.reduce((total, report) => total + report.missing.length, 0);
    if (shouldInit) {
      await createMissingIndexes(reports);
      console.log(`\nCreated ${missingCount} missing schema index(es). No indexes were dropped.`);
    } else if (missingCount > 0) {
      console.log(`\nVerification finished: ${missingCount} schema index(es) are missing.`);
      process.exitCode = 2;
    } else {
      console.log('\nVerification finished successfully.');
    }
  } catch (error) {
    console.error('\nIndex verification aborted:', error.message);
    console.error(
      'Ensure your current machine IP is allowlisted in MongoDB Atlas Network Access (never 0.0.0.0/0) and TLS connectivity is available.'
    );
    process.exitCode = 1;
  } finally {
    if (mongoose.connection.readyState !== 0) await mongoose.disconnect();
  }
};

if (require.main === module) run();

module.exports = {
  MODELS,
  auditModel,
  collectBlockers,
  createMissingIndexes,
  run,
  schemaIndex,
};
