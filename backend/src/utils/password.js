const bcrypt = require('bcryptjs');

const DEFAULT_SALT_ROUNDS = 12;
// Pre-computed dummy hash used to prevent timing-based user enumeration on login
const DUMMY_PASSWORD_HASH =
  '$2b$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy';

const getSaltRounds = () => {
  const parsed = Number(process.env.BCRYPT_SALT_ROUNDS);
  if (Number.isInteger(parsed) && parsed >= 10 && parsed <= 14) {
    return parsed;
  }
  return DEFAULT_SALT_ROUNDS;
};

/**
 * Hashes a plain-text password with bcrypt.
 * @param {string} plainPassword
 * @returns {Promise<string>}
 */
const hashPassword = async (plainPassword) => {
  return bcrypt.hash(plainPassword, getSaltRounds());
};

/**
 * Verifies a plain-text password against a stored bcrypt hash.
 * Runs against a dummy hash if no stored hash is provided to keep timing uniform.
 * @param {string} plainPassword
 * @param {string|null|undefined} passwordHash
 * @returns {Promise<boolean>}
 */
const verifyPassword = async (plainPassword, passwordHash) => {
  if (!passwordHash) {
    await bcrypt.compare(plainPassword, DUMMY_PASSWORD_HASH);
    return false;
  }
  return bcrypt.compare(plainPassword, passwordHash);
};

module.exports = {
  hashPassword,
  verifyPassword,
};
