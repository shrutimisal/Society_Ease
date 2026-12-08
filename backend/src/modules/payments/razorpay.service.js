const crypto = require('crypto');
const Razorpay = require('razorpay');
const { getRazorpayConfig } = require('../../config/razorpay');

const getClient = () => {
  const config = getRazorpayConfig();
  return { config, client: new Razorpay({ key_id: config.keyId, key_secret: config.keySecret }) };
};

const createOrder = async ({ amount, receipt, notes = {} }) => {
  const { client } = getClient();
  return client.orders.create({
    amount,
    currency: 'INR',
    receipt: String(receipt).slice(0, 40),
    notes,
  });
};

const fetchOrder = async (orderId) => {
  const { client } = getClient();
  return client.orders.fetch(orderId);
};

const fetchOrderPayments = async (orderId) => {
  const { client } = getClient();
  return client.orders.fetchPayments(orderId);
};

const fetchPayment = async (paymentId) => {
  const { client } = getClient();
  return client.payments.fetch(paymentId);
};

const verifyCheckoutSignature = ({ orderId, paymentId, signature }) => {
  const { config } = getClient();
  const expected = crypto
    .createHmac('sha256', config.keySecret)
    .update(`${orderId}|${paymentId}`)
    .digest();
  const received = Buffer.from(String(signature || ''), 'hex');
  return received.length === expected.length && crypto.timingSafeEqual(received, expected);
};

const verifyWebhookSignature = ({ rawBody, signature }) => {
  const config = getRazorpayConfig({ requireWebhook: true });
  const expected = crypto
    .createHmac('sha256', config.webhookSecret)
    .update(rawBody)
    .digest();
  const received = Buffer.from(String(signature || ''), 'hex');
  return received.length === expected.length && crypto.timingSafeEqual(received, expected);
};

module.exports = {
  createOrder,
  fetchOrder,
  fetchOrderPayments,
  fetchPayment,
  verifyCheckoutSignature,
  verifyWebhookSignature,
};
