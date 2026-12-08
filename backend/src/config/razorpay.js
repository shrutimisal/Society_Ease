const AppError = require('../utils/appError');

const TEST_KEY_PREFIX = 'rzp_test_';

const getRazorpayConfig = ({ environment = process.env, requireWebhook = false } = {}) => {
  const keyId = String(environment.RAZORPAY_KEY_ID || '').trim();
  const keySecret = String(environment.RAZORPAY_KEY_SECRET || '').trim();
  const webhookSecret = String(environment.RAZORPAY_WEBHOOK_SECRET || '').trim();

  if (!keyId || !keySecret) {
    throw new AppError(
      'Razorpay Test Mode is not configured. Set RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET.',
      503
    );
  }

  if (!keyId.startsWith(TEST_KEY_PREFIX)) {
    throw new AppError(
      'Razorpay integration accepts Test Mode keys only; RAZORPAY_KEY_ID must start with rzp_test_.',
      503
    );
  }

  if (requireWebhook && !webhookSecret) {
    throw new AppError(
      'Razorpay Test Mode webhook secret is not configured. Add RAZORPAY_WEBHOOK_SECRET from the Test Mode Dashboard.',
      503
    );
  }

  return Object.freeze({ keyId, keySecret, webhookSecret });
};

module.exports = { TEST_KEY_PREFIX, getRazorpayConfig };
