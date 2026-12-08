/**
 * Explicit, guarded index migration for resident onboarding.
 *
 * This script does not read .env or modify documents. Review
 * docs/first-society-onboarding.md before running it.
 */
const mongoose = require('mongoose');

const confirmationFlag =
  '--confirm-resident-onboarding-index-migration';
if (!process.argv.includes(confirmationFlag)) {
  console.error(
    `Refusing to run without ${confirmationFlag}. Review docs/first-society-onboarding.md.`
  );
  process.exitCode = 2;
} else if (!process.env.MONGODB_URI) {
  console.error('MONGODB_URI must be provided explicitly in the process environment.');
  process.exitCode = 2;
} else if (process.env.MONGODB_DB_NAME !== 'test') {
  console.error('MONGODB_DB_NAME must be explicitly set to "test" for this migration.');
  process.exitCode = 2;
} else {
  const Society = require('../src/modules/societies/society.model');
  const User = require('../src/modules/users/user.model');
  const Membership = require('../src/modules/memberships/membership.model');
  const ResidentProfile = require('../src/modules/residentProfiles/residentProfile.model');
  const Invitation = require('../src/modules/invitations/invitation.model');

  const assertNoDuplicates = async (collection, groupId, label, match) => {
    const pipeline = [];
    if (match) pipeline.push({ $match: match });
    pipeline.push(
      { $group: { _id: groupId, count: { $sum: 1 } } },
      { $match: { count: { $gt: 1 } } },
      { $limit: 1 }
    );
    const duplicates = await collection.aggregate(pipeline).toArray();
    if (duplicates.length) {
      throw new Error(`Duplicate ${label} values exist; no index changes were made`);
    }
  };

  const migrate = async () => {
    try {
      const uriDatabase = decodeURIComponent(
        new URL(process.env.MONGODB_URI).pathname.replace(/^\/+/, '')
      );
      if (uriDatabase && uriDatabase !== process.env.MONGODB_DB_NAME) {
        throw new Error('MONGODB_URI database path does not match MONGODB_DB_NAME');
      }
      await mongoose.connect(process.env.MONGODB_URI, {
        dbName: 'test',
        autoIndex: false,
        autoCreate: false,
        serverSelectionTimeoutMS: 10000,
      });

      const db = mongoose.connection.db;
      const existing = new Set(
        (await db.listCollections().toArray()).map((collection) => collection.name)
      );
      const users = db.collection(User.collection.collectionName);
      const societies = db.collection(Society.collection.collectionName);

      if (
        !existing.has(users.collectionName) ||
        !existing.has(societies.collectionName) ||
        !existing.has(Membership.collection.collectionName)
      ) {
        throw new Error('Expected users, societies, or memberships collections are missing');
      }

      const societiesWithoutCode = await societies.countDocuments({
        $or: [{ code: { $exists: false } }, { code: null }, { code: '' }],
      });
      if (societiesWithoutCode) {
        throw new Error(
          'Some societies do not have a code; assign approved unique codes before changing indexes'
        );
      }

      await assertNoDuplicates(
        users,
        { $toLower: { $ifNull: ['$email', ''] } },
        'case-insensitive email',
        { email: { $exists: true } }
      );
      await assertNoDuplicates(
        users,
        { $toUpper: { $ifNull: ['$username', ''] } },
        'username',
        { username: { $exists: true } }
      );
      await assertNoDuplicates(
        societies,
        { $toUpper: '$code' },
        'society code',
        { code: { $exists: true } }
      );

      if (existing.has(ResidentProfile.collection.collectionName)) {
        const profiles = db.collection(ResidentProfile.collection.collectionName);
        await assertNoDuplicates(
          profiles,
          { society: '$society', flat: '$flat' },
          'resident profile per society and flat'
        );
        await assertNoDuplicates(
          profiles,
          { $toUpper: { $ifNull: ['$username', ''] } },
          'resident profile username'
        );
        await assertNoDuplicates(
          profiles,
          '$user',
          'resident profile user',
          { user: { $type: 'objectId' } }
        );
      }

      const memberships = db.collection(Membership.collection.collectionName);
      await assertNoDuplicates(
        memberships,
        { user: '$user', society: '$society' },
        'membership per user and society'
      );
      await assertNoDuplicates(
        memberships,
        '$flat',
        'membership per flat',
        { flat: { $type: 'objectId' } }
      );

      if (existing.has(Invitation.collection.collectionName)) {
        const invitations = db.collection(Invitation.collection.collectionName);
        await assertNoDuplicates(invitations, '$profile', 'invitation profile');
        await assertNoDuplicates(invitations, '$codeHash', 'invitation hash');
      }

      const userIndexes = await users.indexes();
      const emailIndex = userIndexes.find(
        (index) =>
          index.key?.email === 1 && Object.keys(index.key).length === 1
      );
      if (emailIndex && emailIndex.unique !== true) {
        throw new Error(
          `Existing email index "${emailIndex.name}" is not unique; no index changes were made`
        );
      }
      if (emailIndex?.sparse !== true) {
        const oldOptions = emailIndex
          ? {
              name: emailIndex.name,
              unique: emailIndex.unique,
              sparse: emailIndex.sparse,
            }
          : null;
        if (emailIndex) await users.dropIndex(emailIndex.name);
        try {
          await users.createIndex(
            { email: 1 },
            { unique: true, sparse: true, name: 'email_1_sparse' }
          );
        } catch (error) {
          if (oldOptions) {
            await users.createIndex(
              { email: 1 },
              {
                unique: oldOptions.unique,
                sparse: oldOptions.sparse,
                name: oldOptions.name,
              }
            );
          }
          throw error;
        }
      }

      await users.createIndex(
        { username: 1 },
        { unique: true, sparse: true, name: 'username_1' }
      );
      await societies.createIndex(
        { code: 1 },
        { unique: true, sparse: true, name: 'code_1' }
      );
      for (const Model of [Membership, ResidentProfile, Invitation]) {
        for (const [keys, options] of Model.schema.indexes()) {
          await Model.collection.createIndex(keys, options);
        }
      }
      console.log(
        'Resident onboarding index migration completed. No documents were changed.'
      );
    } finally {
      if (mongoose.connection.readyState !== 0) {
        await mongoose.disconnect();
      }
    }
  };

  migrate().catch((error) => {
    console.error(`Resident onboarding index migration stopped: ${error.message}`);
    process.exitCode = 1;
  });
}
