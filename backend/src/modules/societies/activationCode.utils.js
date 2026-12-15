const crypto = require('crypto');

const ACTIVATION_CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const ACTIVATION_CODE_PATTERN = /^SE-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$/;

const normalizeActivationCode = (code) =>
  typeof code === 'string' ? code.trim().toUpperCase() : '';

const generateActivationCode = () => {
  const symbols = Array.from({ length: 8 }, () =>
    ACTIVATION_CODE_ALPHABET[crypto.randomInt(ACTIVATION_CODE_ALPHABET.length)]
  );
  return `SE-${symbols.slice(0, 4).join('')}-${symbols.slice(4).join('')}`;
};

const hashActivationCode = (code) =>
  crypto
    .createHash('sha256')
    .update(normalizeActivationCode(code), 'utf8')
    .digest('hex');

const activationCodesMatch = (providedCode, storedHash) => {
  if (typeof storedHash !== 'string' || !/^[a-f0-9]{64}$/.test(storedHash)) {
    return false;
  }
  const normalized = normalizeActivationCode(providedCode);
  if (!ACTIVATION_CODE_PATTERN.test(normalized)) {
    return false;
  }
  const providedHash = Buffer.from(hashActivationCode(normalized), 'hex');
  const expectedHash = Buffer.from(storedHash, 'hex');
  return (
    providedHash.length === expectedHash.length &&
    crypto.timingSafeEqual(providedHash, expectedHash)
  );
};

module.exports = {
  ACTIVATION_CODE_PATTERN,
  normalizeActivationCode,
  generateActivationCode,
  hashActivationCode,
  activationCodesMatch,
};
