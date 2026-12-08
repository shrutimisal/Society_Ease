const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { mock, test } = require('node:test');
const mongoose = require('mongoose');

const { getRazorpayConfig } = require('../src/config/razorpay');
const RazorpayGateway = require('../src/modules/payments/razorpay.service');
const financeService = require('../src/modules/finance/finance.service');
const Bill = require('../src/modules/bills/bill.model');
const Payment = require('../src/modules/payments/payment.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const AuditLog = require('../src/modules/audit/auditLog.model');
const PaymentWebhookEvent = require('../src/modules/payments/paymentWebhookEvent.model');
const {
  validateRazorpayVerificationInput,
} = require('../src/modules/finance/finance.validation');

const withTestConfig = async (callback) => {
  const previous = {
    keyId: process.env.RAZORPAY_KEY_ID,
    keySecret: process.env.RAZORPAY_KEY_SECRET,
  };
  process.env.RAZORPAY_KEY_ID = 'rzp_test_unit';
  process.env.RAZORPAY_KEY_SECRET = crypto.randomBytes(32).toString('hex');
  try {
    return await callback(process.env.RAZORPAY_KEY_SECRET);
  } finally {
    if (previous.keyId === undefined) delete process.env.RAZORPAY_KEY_ID;
    else process.env.RAZORPAY_KEY_ID = previous.keyId;
    if (previous.keySecret === undefined) delete process.env.RAZORPAY_KEY_SECRET;
    else process.env.RAZORPAY_KEY_SECRET = previous.keySecret;
  }
};

test('Razorpay configuration accepts Test Mode only and never requires a webhook secret for checkout', () => {
  const secret = crypto.randomBytes(16).toString('hex');
  const config = getRazorpayConfig({
    environment: {
      RAZORPAY_KEY_ID: 'rzp_test_config',
      RAZORPAY_KEY_SECRET: secret,
    },
  });
  assert.equal(config.keyId, 'rzp_test_config');
  assert.equal(config.keySecret, secret);
  assert.throws(
    () =>
      getRazorpayConfig({
        environment: {
          RAZORPAY_KEY_ID: 'rzp_live_config',
          RAZORPAY_KEY_SECRET: secret,
        },
      }),
    /Test Mode keys only/
  );
  assert.throws(
    () =>
      getRazorpayConfig({
        environment: {
          RAZORPAY_KEY_ID: 'rzp_test_config',
          RAZORPAY_KEY_SECRET: secret,
        },
        requireWebhook: true,
      }),
    /webhook secret is not configured/
  );
});

test('Checkout signature verification uses the server Test Mode secret', async () => {
  await withTestConfig(async (secret) => {
    const orderId = 'order_test_123';
    const paymentId = 'pay_test_123';
    const signature = crypto
      .createHmac('sha256', secret)
      .update(`${orderId}|${paymentId}`)
      .digest('hex');
    assert.equal(
      RazorpayGateway.verifyCheckoutSignature({ orderId, paymentId, signature }),
      true
    );
    assert.equal(
      RazorpayGateway.verifyCheckoutSignature({
        orderId,
        paymentId,
        signature: `${signature.slice(0, -1)}${signature.endsWith('0') ? '1' : '0'}`,
      }),
      false
    );
  });
});

test('Razorpay verification input rejects client amount and status fields', () => {
  assert.deepEqual(
    validateRazorpayVerificationInput({
      razorpay_order_id: 'order_test_123',
      razorpay_payment_id: 'pay_test_123',
      razorpay_signature: 'a'.repeat(64),
    }),
    {
      orderId: 'order_test_123',
      paymentId: 'pay_test_123',
      signature: 'a'.repeat(64),
    }
  );
  assert.throws(
    () =>
      validateRazorpayVerificationInput({
        razorpay_order_id: 'order_test_123',
        razorpay_payment_id: 'pay_test_123',
        razorpay_signature: 'a'.repeat(64),
        amount: 1,
      }),
    /Field "amount" is not allowed/
  );
});

test('Resident Pay Now creates one Test Mode order and reuses it on repeat', async () => {
  await withTestConfig(async () => {
    const societyId = new mongoose.Types.ObjectId();
    const flatId = new mongoose.Types.ObjectId();
    const billId = new mongoose.Types.ObjectId();
    const paymentId = new mongoose.Types.ObjectId();
    const userId = new mongoose.Types.ObjectId();
    const bill = {
      _id: billId,
      society: societyId,
      flat: flatId,
      totalAmount: 1250,
      status: 'unpaid',
    };
    let payment = null;
    let gatewayCalls = 0;
    mock.method(Bill, 'findOne', async (filter) => {
      assert.equal(String(filter._id), String(billId));
      assert.equal(String(filter.society), String(societyId));
      assert.equal(String(filter.flat), String(flatId));
      return bill;
    });
    mock.method(Payment, 'findOne', async () => payment);
    mock.method(Payment, 'exists', async () => false);
    mock.method(Payment, 'create', async (input) => {
      payment = {
        ...input,
        _id: paymentId,
        society: societyId,
        flat: flatId,
        bill: billId,
        payer: userId,
        $locals: {},
        save: async function () {},
      };
      return payment;
    });
    mock.method(RazorpayGateway, 'createOrder', async ({ amount }) => {
      gatewayCalls += 1;
      assert.equal(amount, 125000);
      return {
        id: 'order_test_reused',
        amount,
        currency: 'INR',
        status: 'created',
      };
    });

    try {
      const membership = { role: 'resident', flatId: String(flatId) };
      const first = await financeService.createRazorpayOrder({
        societyId,
        billId,
        userId,
        membership,
      });
      const second = await financeService.createRazorpayOrder({
        societyId,
        billId,
        userId,
        membership,
      });
      assert.equal(first.orderId, 'order_test_reused');
      assert.equal(first.reused, false);
      assert.equal(second.orderId, 'order_test_reused');
      assert.equal(second.reused, true);
      assert.equal(gatewayCalls, 1);
    } finally {
      mock.restoreAll();
    }
  });
});

test('Payment and webhook models declare database-backed duplicate protection', () => {
  const paymentIndexes = Payment.schema.indexes();
  assert.ok(
    paymentIndexes.some(
      ([fields, options]) =>
        fields.gatewayPaymentId === 1 && options.unique === true
    )
  );
  assert.ok(
    paymentIndexes.some(
      ([fields, options]) =>
        fields.bill === 1 &&
        options.unique === true &&
        options.partialFilterExpression?.paymentMethod === 'online' &&
        options.partialFilterExpression?.status === 'initiated'
    )
  );
  assert.ok(
    PaymentWebhookEvent.schema.indexes().some(
      ([fields, options]) =>
        fields.provider === 1 && fields.eventId === 1 && options.unique === true
    )
  );
});

test('duplicate webhook event claims are recognized without reprocessing', async () => {
  const event = { _id: new mongoose.Types.ObjectId(), status: 'completed' };
  mock.method(PaymentWebhookEvent, 'create', async () => {
    const error = new Error('duplicate');
    error.code = 11000;
    throw error;
  });
  mock.method(PaymentWebhookEvent, 'findOne', async (filter) => {
    assert.equal(filter.provider, 'razorpay');
    assert.equal(filter.eventId, 'evt_test_duplicate');
    return event;
  });
  try {
    const result = await financeService.claimWebhookEvent({
      eventId: 'evt_test_duplicate',
      eventType: 'payment.captured',
      gatewayOrderId: 'order_test_123',
      gatewayPaymentId: 'pay_test_123',
      payloadHash: 'hash',
    });
    assert.equal(result.duplicate, true);
    assert.equal(result.event.status, 'completed');
  } finally {
    mock.restoreAll();
  }
});

test('Razorpay webhook completion uses ordered session creates and remains atomic', async () => {
  const societyId = new mongoose.Types.ObjectId();
  const flatId = new mongoose.Types.ObjectId();
  const billId = new mongoose.Types.ObjectId();
  const paymentId = new mongoose.Types.ObjectId();
  const payerId = new mongoose.Types.ObjectId();
  const session = {
    withTransaction: async (operation) => operation(session),
    endSession: async () => {},
  };
  const queryResult = (value) => ({
    session: async () => value,
    then: (resolve, reject) => Promise.resolve(value).then(resolve, reject),
  });
  const payment = {
    _id: paymentId,
    society: societyId,
    flat: flatId,
    bill: billId,
    payer: payerId,
    paymentMethod: 'online',
    amount: 1250,
    status: 'initiated',
    gatewayOrderId: 'order_test_completion',
    gatewayPaymentId: null,
    gatewayCurrency: 'INR',
    gatewayAmount: 125000,
    gatewayStatus: 'created',
    gatewayOrderState: 'created',
    verification: {},
    $locals: {},
    async save(options) {
      assert.equal(options.session, session);
    },
  };
  const bill = {
    _id: billId,
    society: societyId,
    flat: flatId,
    billNumber: 'BILL-TEST-001',
    totalAmount: 1250,
    status: 'unpaid',
    chargeBreakdown: { parking: 250 },
    async save(options) {
      assert.equal(options.session, session);
    },
  };
  const gatewayPayment = {
    id: 'pay_test_completion',
    order_id: 'order_test_completion',
    amount: 125000,
    currency: 'INR',
    status: 'captured',
  };
  let receiptCreateOptions;
  let auditCreateOptions;
  let receiptDocuments;
  let auditDocuments;

  mock.method(mongoose, 'startSession', async () => session);
  mock.method(Payment, 'findOne', (filter) => {
    if (filter.gatewayPaymentId) return queryResult(null);
    return queryResult(payment);
  });
  mock.method(Bill, 'findOne', () => queryResult(bill));
  mock.method(Receipt, 'create', async (documents, options) => {
    receiptDocuments = documents;
    receiptCreateOptions = options;
    return documents.map((document, index) => ({
      ...document,
      _id: new mongoose.Types.ObjectId(),
    }));
  });
  mock.method(AuditLog, 'create', async (documents, options) => {
    auditDocuments = documents;
    auditCreateOptions = options;
    return documents;
  });
  mock.method(RazorpayGateway, 'fetchOrder', async () => ({
    id: 'order_test_completion',
    amount: 125000,
    currency: 'INR',
    status: 'paid',
  }));
  mock.method(RazorpayGateway, 'fetchPayment', async () => gatewayPayment);

  try {
    const result = await financeService.processRazorpayWebhook({
      eventType: 'payment.captured',
      payload: { payment: { entity: gatewayPayment } },
    });

    assert.equal(result.payment.status, 'completed');
    assert.equal(result.receipts.length, 2);
    assert.equal(payment.status, 'completed');
    assert.equal(payment.gatewayPaymentId, gatewayPayment.id);
    assert.equal(bill.status, 'paid');
    assert.equal(receiptDocuments.length, 2);
    assert.equal(receiptCreateOptions.session, session);
    assert.equal(receiptCreateOptions.ordered, true);
    assert.equal(auditDocuments.length, 4);
    assert.equal(auditCreateOptions.session, session);
    assert.equal(auditCreateOptions.ordered, true);
  } finally {
    mock.restoreAll();
  }
});

test('completed Razorpay verification is idempotent and does not issue receipts again', async () => {
  const societyId = new mongoose.Types.ObjectId();
  const flatId = new mongoose.Types.ObjectId();
  const billId = new mongoose.Types.ObjectId();
  const paymentId = new mongoose.Types.ObjectId();
  const payment = {
    _id: paymentId,
    society: societyId,
    flat: flatId,
    bill: billId,
    payer: new mongoose.Types.ObjectId(),
    paymentMethod: 'online',
    status: 'completed',
    gatewayOrderId: 'order_test_idempotent',
    gatewayPaymentId: 'pay_test_idempotent',
    amount: 500,
  };
  const receipt = {
    _id: new mongoose.Types.ObjectId(),
    society: societyId,
    flat: flatId,
    bill: billId,
    payment: paymentId,
    chargeType: 'maintenance',
    receiptNumber: 'RCT-TEST-M',
    amountReceived: 500,
    paymentDate: new Date(),
    issuedAt: new Date(),
  };
  let gatewayCalls = 0;
  mock.method(Payment, 'findOne', async (filter) => {
    assert.equal(filter.gatewayOrderId, payment.gatewayOrderId);
    return payment;
  });
  mock.method(Receipt, 'find', async (filter) => {
    assert.equal(String(filter.payment), String(paymentId));
    return [receipt];
  });
  mock.method(RazorpayGateway, 'verifyCheckoutSignature', () => {
    gatewayCalls += 1;
    return false;
  });

  try {
    const result = await financeService.verifyRazorpayPayment({
      societyId,
      userId: payment.payer,
      membership: { role: 'resident', flatId: String(flatId) },
      orderId: payment.gatewayOrderId,
      paymentId: payment.gatewayPaymentId,
      signature: 'unused',
    });
    assert.equal(result.payment.status, 'completed');
    assert.equal(result.receipts.length, 1);
    assert.equal(gatewayCalls, 0);
  } finally {
    mock.restoreAll();
  }
});
