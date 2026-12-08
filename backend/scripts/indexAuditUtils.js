const { isDeepStrictEqual } = require('node:util');

const INDEX_OPTION_KEYS = Object.freeze([
  'unique',
  'sparse',
  'partialFilterExpression',
  'expireAfterSeconds',
  'collation',
]);

const clone = (value) =>
  value === undefined ? undefined : JSON.parse(JSON.stringify(value));

const keySignature = (key) => JSON.stringify(Object.entries(key));

const sameIndexKey = (left, right) => keySignature(left) === keySignature(right);

const normalizeOption = (index, key) => {
  if (key === 'unique' || key === 'sparse') return Boolean(index[key]);
  return index[key] === undefined ? null : clone(index[key]);
};

const comparableOptions = (index) =>
  Object.fromEntries(
    INDEX_OPTION_KEYS.map((key) => [key, normalizeOption(index, key)])
  );

const optionDifferences = (expected, actual) =>
  INDEX_OPTION_KEYS.filter(
    (key) =>
      !isDeepStrictEqual(
        normalizeOption(expected, key),
        normalizeOption(actual, key)
      )
  ).map((key) => ({
    option: key,
    expected: normalizeOption(expected, key),
    actual: normalizeOption(actual, key),
  }));

const sameIndexDefinition = (expected, actual) =>
  sameIndexKey(expected.key, actual.key) && optionDifferences(expected, actual).length === 0;

const sameNamedIndexDefinition = (expected, actual) =>
  expected.name === actual.name && sameIndexDefinition(expected, actual);

const unexpectedIndexOptionKeys = (index) => {
  const allowed = new Set([
    'v',
    'key',
    'name',
    'ns',
    ...INDEX_OPTION_KEYS,
  ]);
  return Object.keys(index).filter((key) => !allowed.has(key));
};

const sameKeyParallelPartialIndex = (expected, actual) =>
  sameIndexKey(expected.key, actual.key) &&
  expected.partialFilterExpression &&
  actual.partialFilterExpression &&
  !isDeepStrictEqual(
    expected.partialFilterExpression,
    actual.partialFilterExpression
  );

const describeIndex = (index) => ({
  name: index.name || null,
  key: clone(index.key),
  options: comparableOptions(index),
});

const buildDuplicateMatch = (index) => {
  const predicates = [];
  if (index.partialFilterExpression) {
    predicates.push(clone(index.partialFilterExpression));
  }
  if (index.sparse) {
    for (const field of Object.keys(index.key)) {
      predicates.push({ [field]: { $exists: true } });
    }
  }
  if (predicates.length === 0) return {};
  return predicates.length === 1 ? predicates[0] : { $and: predicates };
};

const buildDuplicateGroupId = (index) =>
  Object.fromEntries(Object.keys(index.key).map((field) => [field, `$${field}`]));

const buildDuplicatePipeline = (index, { sampleLimit = 5 } = {}) => {
  const match = buildDuplicateMatch(index);
  const matchStage = Object.keys(match).length > 0 ? [{ $match: match }] : [];
  const groupStage = {
    $group: {
      _id: buildDuplicateGroupId(index),
      count: { $sum: 1 },
    },
  };
  return {
    count: [
      ...matchStage,
      groupStage,
      { $match: { count: { $gt: 1 } } },
      { $count: 'duplicateGroups' },
    ],
    samples: [
      ...matchStage,
      groupStage,
      { $match: { count: { $gt: 1 } } },
      { $project: { _id: 0, count: 1 } },
      { $limit: sampleLimit },
    ],
  };
};

const findDuplicateGroups = async (collection, index, options = {}) => {
  const pipeline = buildDuplicatePipeline(index, options);
  const [countResult, samples] = await Promise.all([
    collection.aggregate(pipeline.count).toArray(),
    collection.aggregate(pipeline.samples).toArray(),
  ]);
  return {
    duplicateGroups: countResult[0]?.duplicateGroups || 0,
    samples,
  };
};

module.exports = {
  INDEX_OPTION_KEYS,
  buildDuplicateGroupId,
  buildDuplicateMatch,
  buildDuplicatePipeline,
  comparableOptions,
  describeIndex,
  findDuplicateGroups,
  keySignature,
  optionDifferences,
  sameIndexDefinition,
  sameIndexKey,
  sameNamedIndexDefinition,
  sameKeyParallelPartialIndex,
  unexpectedIndexOptionKeys,
};
