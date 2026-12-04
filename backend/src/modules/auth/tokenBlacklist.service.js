/**
 * In-memory JWT revocation store keyed by token JTI with expiration pruning.
 * Single-instance implementation; swap for Redis in horizontally scaled deployments.
 */
const revokedTokens = new Map();

const pruneExpired = (nowMs = Date.now()) => {
  for (const [jti, expiresAtMs] of revokedTokens.entries()) {
    if (expiresAtMs <= nowMs) {
      revokedTokens.delete(jti);
    }
  }
};

// Periodic cleanup every 5 minutes without keeping the event loop alive
const cleanupTimer = setInterval(() => pruneExpired(), 5 * 60 * 1000);
if (typeof cleanupTimer.unref === 'function') {
  cleanupTimer.unref();
}

/**
 * Revokes a token JTI until its natural expiration timestamp (Unix seconds).
 * @param {string} jti
 * @param {number} expSeconds
 */
const revokeToken = (jti, expSeconds) => {
  if (!jti) return;
  const expiresAtMs =
    typeof expSeconds === 'number'
      ? expSeconds * 1000
      : Date.now() + 15 * 60 * 1000;
  revokedTokens.set(jti, expiresAtMs);
};

/**
 * Checks whether a token JTI has been explicitly revoked and has not yet expired.
 * @param {string} jti
 * @returns {boolean}
 */
const isTokenRevoked = (jti) => {
  if (!jti) return false;
  const expiresAtMs = revokedTokens.get(jti);
  if (!expiresAtMs) return false;
  if (expiresAtMs <= Date.now()) {
    revokedTokens.delete(jti);
    return false;
  }
  return true;
};

/**
 * Clears all revoked tokens (for test isolation).
 */
const clearRevokedTokens = () => {
  revokedTokens.clear();
};

module.exports = {
  revokeToken,
  isTokenRevoked,
  clearRevokedTokens,
};
