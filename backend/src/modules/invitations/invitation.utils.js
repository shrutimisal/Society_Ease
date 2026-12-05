const crypto = require('crypto');

const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const CODE_PATTERN = /^SE-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$/;

const normalizeInvitationCode = (code) =>
  typeof code === 'string' ? code.trim().toUpperCase() : '';

const generateInvitationCode = () => {
  const symbols = Array.from({ length: 8 }, () =>
    CODE_ALPHABET[crypto.randomInt(CODE_ALPHABET.length)]
  );
  return `SE-${symbols.slice(0, 4).join('')}-${symbols.slice(4).join('')}`;
};

const hashInvitationCode = (code) =>
  crypto
    .createHash('sha256')
    .update(normalizeInvitationCode(code), 'utf8')
    .digest('hex');

const invitationCodesMatch = (providedCode, storedHash) => {
  if (typeof storedHash !== 'string' || !/^[a-f0-9]{64}$/.test(storedHash)) {
    return false;
  }
  const providedHash = Buffer.from(hashInvitationCode(providedCode), 'hex');
  const expectedHash = Buffer.from(storedHash, 'hex');
  return (
    providedHash.length === expectedHash.length &&
    crypto.timingSafeEqual(providedHash, expectedHash)
  );
};

module.exports = {
  CODE_PATTERN,
  normalizeInvitationCode,
  generateInvitationCode,
  hashInvitationCode,
  invitationCodesMatch,
};
