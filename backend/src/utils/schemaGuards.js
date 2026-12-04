/**
 * Shared Mongoose schema and query-update guard utilities.
 * Prevents mutation bypasses via findOneAndUpdate, updateOne, updateMany, and replaceOne.
 */

const QUERY_UPDATE_HOOKS = [
  'findOneAndUpdate',
  'updateOne',
  'updateMany',
  'replaceOne',
];

const QUERY_DELETE_HOOKS = ['findOneAndDelete', 'deleteOne', 'deleteMany'];

const SENSITIVE_KEY_PATTERN =
  /(^pin$|upipin|mpin|atmpin|cardpin|password|passcode|secret|token|apikey|privatekey|authorization|authheader|cookie|sessionid|cvv|cvc|cardnumber|cardno|cardexpiry|expirydate)/i;

/**
 * Extracts all field paths targeted by a Mongoose update payload (object or pipeline).
 * @param {Object|Array} update
 * @returns {{ paths: string[], hasPipeline: boolean, hasReplaceStage: boolean }}
 */
const extractUpdatePaths = (update) => {
  const paths = new Set();

  if (!update || typeof update !== 'object') {
    return { paths: [], hasPipeline: false, hasReplaceStage: false };
  }

  if (Array.isArray(update)) {
    let hasReplaceStage = false;
    for (const stage of update) {
      if (!stage || typeof stage !== 'object') continue;
      if (stage.$replaceRoot || stage.$replaceWith) {
        hasReplaceStage = true;
      }
      for (const op of ['$set', '$addFields', '$project']) {
        if (stage[op] && typeof stage[op] === 'object') {
          Object.keys(stage[op]).forEach((k) => paths.add(k));
        }
      }
      if (stage.$unset) {
        const unsetFields = Array.isArray(stage.$unset)
          ? stage.$unset
          : [stage.$unset];
        unsetFields.forEach((f) => {
          if (typeof f === 'string') paths.add(f);
        });
      }
    }
    return {
      paths: Array.from(paths),
      hasPipeline: true,
      hasReplaceStage,
    };
  }

  for (const [key, value] of Object.entries(update)) {
    if (key.startsWith('$')) {
      if (key === '$rename' && value && typeof value === 'object') {
        for (const [fromPath, toPath] of Object.entries(value)) {
          paths.add(fromPath);
          if (typeof toPath === 'string') {
            paths.add(toPath);
          }
        }
      } else if (value && typeof value === 'object' && !Array.isArray(value)) {
        Object.keys(value).forEach((k) => paths.add(k));
      }
    } else {
      paths.add(key);
    }
  }

  return {
    paths: Array.from(paths),
    hasPipeline: false,
    hasReplaceStage: false,
  };
};

/**
 * Checks whether any updated path intersects a list of protected fields
 * (handles exact match, nested dotted child paths, and parent object overwrite).
 * @param {string[]} paths
 * @param {string[]} protectedFields
 * @returns {string|null}
 */
const findProtectedFieldViolation = (paths, protectedFields) => {
  for (const path of paths) {
    for (const field of protectedFields) {
      if (
        path === field ||
        path.startsWith(`${field}.`) ||
        field.startsWith(`${path}.`)
      ) {
        return field;
      }
    }
  }
  return null;
};

/**
 * Registers Mongoose pre-save and query-update hooks that prevent modification
 * of immutable fields via save(), findOneAndUpdate(), updateOne(), updateMany(), or replaceOne().
 * @param {import('mongoose').Schema} schema
 * @param {string[]} immutableFields
 * @param {string} modelLabel
 */
const protectImmutableFields = (schema, immutableFields, modelLabel) => {
  schema.pre('save', function () {
    if (this.isNew) return;
    for (const field of immutableFields) {
      if (this.isModified(field)) {
        throw new Error(
          `${modelLabel} field "${field}" is immutable once created`
        );
      }
    }
  });

  for (const hook of QUERY_UPDATE_HOOKS) {
    schema.pre(hook, function () {
      if (hook === 'replaceOne') {
        throw new Error(
          `replaceOne is not permitted on ${modelLabel} due to immutable fields`
        );
      }

      const options = this.getOptions ? this.getOptions() : {};
      if (options.overwrite || options.overwriteImmutable) {
        throw new Error(
          `Overwrite updates are not permitted on ${modelLabel} due to immutable fields`
        );
      }

      const update = this.getUpdate();
      const { paths, hasReplaceStage } = extractUpdatePaths(update);

      if (hasReplaceStage) {
        throw new Error(
          `Replacement pipeline stages are not permitted on ${modelLabel}`
        );
      }

      const violated = findProtectedFieldViolation(paths, immutableFields);
      if (violated) {
        throw new Error(
          `${modelLabel} field "${violated}" is immutable and cannot be modified`
        );
      }
    });
  }
};

/**
 * Registers Mongoose hooks making a model strictly append-only (no updates or deletes).
 * @param {import('mongoose').Schema} schema
 * @param {string} modelLabel
 */
const enforceAppendOnly = (schema, modelLabel) => {
  schema.pre('save', function () {
    if (!this.isNew) {
      throw new Error(`${modelLabel} is immutable and cannot be modified`);
    }
  });

  schema.pre('deleteOne', { document: true, query: false }, function () {
    throw new Error(`${modelLabel} is immutable and cannot be deleted`);
  });

  for (const hook of QUERY_UPDATE_HOOKS) {
    schema.pre(hook, function () {
      throw new Error(
        `${modelLabel} is immutable and cannot be modified via ${hook}`
      );
    });
  }

  for (const hook of QUERY_DELETE_HOOKS) {
    schema.pre(hook, function () {
      throw new Error(
        `${modelLabel} is immutable and cannot be deleted via ${hook}`
      );
    });
  }
};

/**
 * Reads an assigned field value from a Mongoose update object (direct or $set/$setOnInsert).
 * @param {Object|Array} update
 * @param {string} fieldPath
 * @returns {{ present: boolean, value: any }}
 */
const getUpdateFieldValue = (update, fieldPath) => {
  if (!update || typeof update !== 'object') {
    return { present: false, value: undefined };
  }

  if (Array.isArray(update)) {
    for (const stage of update) {
      if (stage && stage.$set && Object.prototype.hasOwnProperty.call(stage.$set, fieldPath)) {
        return { present: true, value: stage.$set[fieldPath] };
      }
    }
    return { present: false, value: undefined };
  }

  if (Object.prototype.hasOwnProperty.call(update, fieldPath)) {
    return { present: true, value: update[fieldPath] };
  }

  for (const op of ['$set', '$setOnInsert']) {
    if (
      update[op] &&
      typeof update[op] === 'object' &&
      Object.prototype.hasOwnProperty.call(update[op], fieldPath)
    ) {
      return { present: true, value: update[op][fieldPath] };
    }
  }

  // Handle nested object assignment like { verification: { verifiedBy: ... } }
  const dotIdx = fieldPath.indexOf('.');
  if (dotIdx !== -1) {
    const parent = fieldPath.slice(0, dotIdx);
    const child = fieldPath.slice(dotIdx + 1);
    const parentCheck = getUpdateFieldValue(update, parent);
    if (
      parentCheck.present &&
      parentCheck.value &&
      typeof parentCheck.value === 'object' &&
      Object.prototype.hasOwnProperty.call(parentCheck.value, child)
    ) {
      return { present: true, value: parentCheck.value[child] };
    }
  }

  return { present: false, value: undefined };
};

/**
 * Recursively scans metadata objects/arrays for forbidden sensitive key names.
 * @param {any} value
 * @param {WeakSet<object>} visited
 * @param {number} depth
 * @returns {string|null} Matching forbidden key name, or null if clean
 */
const findSensitiveMetadataKey = (value, visited = new WeakSet(), depth = 0) => {
  if (!value || typeof value !== 'object' || depth > 12) {
    return null;
  }

  if (visited.has(value)) {
    return null;
  }
  visited.add(value);

  if (Array.isArray(value)) {
    for (const item of value) {
      const match = findSensitiveMetadataKey(item, visited, depth + 1);
      if (match) return match;
    }
    return null;
  }

  for (const [key, nestedValue] of Object.entries(value)) {
    const normalized = key.replace(/[_-]/g, '');
    if (SENSITIVE_KEY_PATTERN.test(normalized)) {
      return key;
    }
    const match = findSensitiveMetadataKey(nestedValue, visited, depth + 1);
    if (match) return match;
  }

  return null;
};

module.exports = {
  QUERY_UPDATE_HOOKS,
  QUERY_DELETE_HOOKS,
  extractUpdatePaths,
  findProtectedFieldViolation,
  protectImmutableFields,
  enforceAppendOnly,
  getUpdateFieldValue,
  findSensitiveMetadataKey,
};
