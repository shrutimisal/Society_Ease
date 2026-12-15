const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { mock, test } = require('node:test');
const mongoose = require('mongoose');

const { getRazorpayConfig } = require('../src/config/razorpay');
const RazorpayGateway = require('../src/modules/payments/razorpay.service');
const financeService = require('../src/modules/finance/finance.service');
const { handleRazorpayWebhook } = require('../src/modules/payments/razorpay.webhook.controller');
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

const createSignedWebhookReq = ({ secret, eventId, bodyObj }) => {
  const rawBody = Buffer.from(JSON.stringify(bodyObj), 'utf8');
  const signature = crypto
    .createHmac('sha256', secret)
    .update(rawBody)
    .digest('hex');
  const headers = {
    'x-razorpay-signature': signature,
    'x-razorpay-event-id': eventId,
  };
  return {
    body: rawBody,
    get(name) {
      return headers[String(name || '').toLowerCase()];
    },
  };
};

const createMockRes = () => ({
  statusCode: 200,
  payload: null,
  status(code) {
    this.statusCode = code;
    return this;
  },
  json(body) {
    this.payload = body;
    return this;
  },
});

const installWebhookStoreMocks = (initialEvents = []) => {
  const store = new Map(initialEvents.map((doc) => [`${doc.provider || 'razorpay'}:${doc.eventId}`, { ...doc }]));
  const matchesTimestampCutoff = (val, lte) =>
    val instanceof Date ? val.getTime() <= lte.getTime() : Boolean(val) && new Date(val).getTime() <= lte.getTime();
  const matchesReclaimBranch = (doc, branch) => {
    if (branch.status && doc.status !== branch.status) return false;
    if (branch.processingStartedAt?.$lte) {
      return matchesTimestampCutoff(doc.processingStartedAt, branch.processingStartedAt.$lte);
    }
    if (branch.$or) {
      return (
        (branch.processingStartedAt === null && doc.processingStartedAt === null) ||
        (branch.processingStartedAt?.$exists === false && doc.processingStartedAt === undefined)
      ) && branch.$or.some((sub) => {
        if (sub.updatedAt?.$lte) return matchesTimestampCutoff(doc.updatedAt, sub.updatedAt.$lte);
        if (sub.createdAt?.$lte) return matchesTimestampCutoff(doc.createdAt, sub.createdAt.$lte);
        return false;
      });
    }
    return true;
  };

  mock.method(PaymentWebhookEvent, 'create', async (input) => {
    const key = `${input.provider || 'razorpay'}:${input.eventId}`;
    if (store.has(key)) {
      const err = new Error('duplicate key');
      err.code = 11000;
      throw err;
    }
    const created = {
      _id: new mongoose.Types.ObjectId(),
      provider: 'razorpay',
      attemptCount: 1,
      createdAt: new Date(),
      updatedAt: new Date(),
      ...input,
    };
    store.set(key, created);
    return { ...created };
  });

  mock.method(PaymentWebhookEvent, 'findOne', async ({ provider = 'razorpay', eventId }) => {
    const found = store.get(`${provider}:${eventId}`);
    return found ? { ...found } : null;
  });

  mock.method(PaymentWebhookEvent, 'findOneAndUpdate', async (filter, update) => {
    const doc = store.get(`${filter.provider || 'razorpay'}:${filter.eventId}`);
    if (!doc) return null;
    if (filter._id && String(doc._id) !== String(filter._id)) return null;
    const branches = filter.$or || [filter];
    if (!branches.some((branch) => matchesReclaimBranch(doc, branch))) return null;
    Object.assign(doc, update.$set || {});
    if (update.$inc?.attemptCount) {
      doc.attemptCount = (doc.attemptCount || 1) + update.$inc.attemptCount;
    }
    doc.updatedAt = new Date();
    return { ...doc };
  });

  mock.method(PaymentWebhookEvent, 'updateOne', async (filter, update) => {
    const doc = store.get(`${filter.provider || 'razorpay'}:${filter.eventId}`);
    if (!doc) return { matchedCount: 0, modifiedCount: 0 };
    if (filter.processingToken && doc.processingToken !== filter.processingToken) {
      return { matchedCount: 0, modifiedCount: 0 };
    }
    Object.assign(doc, update.$set || {});
    doc.updatedAt = new Date();
    return { matchedCount: 1, modifiedCount: 1 };
  });

  return store;
};

test('offline residential payment issues separate maintenance and parking receipts for the same bill and payment', async () => {
  const societyId = new mongoose.Types.ObjectId();
  const flatId = new mongoose.Types.ObjectId();
  const billId = new mongoose.Types.ObjectId();
  const paymentId = new mongoose.Types.ObjectId();
  const payerId = new mongoose.Types.ObjectId();
  const verifierId = new mongoose.Types.ObjectId();

  const session = {
    withTransaction: async (fn) => fn(session),
    endSession: async () => {},
  };
  const queryResult = (value) => ({
    session: async () => value,
    then: (resolve, reject) => Promise.resolve(value).then(resolve, reject),
  });

  const bill = {
    _id: billId,
    society: societyId,
    unitType: 'flat',
    flat: flatId,
    billNumber: 'BILL-202612-A101',
    chargeBreakdown: {
      maintenance: 2200,
      water: 0,
      sinkingFund: 0,
      repairFund: 0,
      parking: 500,
      other: 0,
    },
    totalAmount: 2700,
    status: 'unpaid',
    async save(options) {
      assert.equal(options.session, session);
    },
  };
  const payment = {
    _id: paymentId,
    society: societyId,
    unitType: 'flat',
    flat: flatId,
    bill: billId,
    payer: payerId,
    paymentMethod: 'offline',
    offlineMode: 'upi',
    transactionReference: 'UTR-SPLIT-101',
    amount: 2700,
    status: 'pending_verification',
    verification: {},
    $locals: {},
    async save(options) {
      assert.equal(options.session, session);
    },
  };

  let createdReceipts = [];
  let createOptions;
  mock.method(mongoose, 'startSession', async () => session);
  mock.method(Payment, 'findOne', () => queryResult(payment));
  mock.method(Bill, 'findOne', () => queryResult(bill));
  mock.method(Receipt, 'create', async (docs, options) => {
    createOptions = options;
    createdReceipts = docs.map((d) => ({ ...d, _id: new mongoose.Types.ObjectId() }));
    return createdReceipts;
  });
  mock.method(AuditLog, 'create', async (docs) => docs);

  try {
    const result = await financeService.verifyOfflinePayment({
      societyId: String(societyId),
      paymentId: String(paymentId),
      actorId: String(verifierId),
      decision: 'approve',
    });

    assert.equal(createOptions.session, session);
    assert.equal(createOptions.ordered, true);
    assert.equal(result.payment.status, 'completed');
    assert.equal(bill.status, 'paid');
    assert.equal(result.receipts.length, 2);

    const byType = new Map(result.receipts.map((r) => [r.chargeType, r]));
    assert.equal(byType.get('maintenance').amountReceived, 2200);
    assert.equal(byType.get('parking').amountReceived, 500);
    assert.equal(byType.get('maintenance').receiptNumber, 'RCT-BILL-202612-A101-M');
    assert.equal(byType.get('parking').receiptNumber, 'RCT-BILL-202612-A101-P');
    assert.equal(byType.get('maintenance').billId, String(billId));
    assert.equal(byType.get('parking').billId, String(billId));
    assert.equal(byType.get('maintenance').paymentId, String(paymentId));
    assert.equal(byType.get('parking').paymentId, String(paymentId));
  } finally {
    mock.restoreAll();
  }
});

test('webhook retry recovers stale interrupted processing events, fences zombie workers, and handles duplicate delivery idempotently', async () => {
  await withTestConfig(async () => {
    const prevWebhookSecret = process.env.RAZORPAY_WEBHOOK_SECRET;
    const webhookSecret = crypto.randomBytes(24).toString('hex');
    process.env.RAZORPAY_WEBHOOK_SECRET = webhookSecret;

    try {
      const eventId = 'evt_crash_recovery_1';
      const orderId = 'order_crash_1';
      const gatewayPaymentId = 'pay_crash_1';
      const bodyObj = {
        event: 'payment.captured',
        payload: {
          payment: {
            entity: {
              id: gatewayPaymentId,
              order_id: orderId,
              amount: 180000,
              currency: 'INR',
              status: 'captured',
            },
          },
        },
      };
      const rawBody = Buffer.from(JSON.stringify(bodyObj), 'utf8');
      const payloadHash = crypto.createHash('sha256').update(rawBody).digest('hex');

      const staleStartedAt = new Date(Date.now() - 10 * 60 * 1000);
      const staleToken = 'stale-crashed-token';
      const store = installWebhookStoreMocks([
        {
          _id: new mongoose.Types.ObjectId(),
          provider: 'razorpay',
          eventId,
          eventType: 'payment.captured',
          gatewayOrderId: orderId,
          gatewayPaymentId,
          payloadHash,
          status: 'processing',
          processingStartedAt: staleStartedAt,
          processingToken: staleToken,
          attemptCount: 1,
          createdAt: staleStartedAt,
          updatedAt: staleStartedAt,
        },
      ]);

      const queryResult = (value) => ({
        session: async () => value,
        then: (resolve, reject) => Promise.resolve(value).then(resolve, reject),
      });
      const session = {
        withTransaction: async (fn) => fn(session),
        endSession: async () => {},
      };
      const societyId = new mongoose.Types.ObjectId();
      const flatId = new mongoose.Types.ObjectId();
      const billId = new mongoose.Types.ObjectId();
      const paymentId = new mongoose.Types.ObjectId();
      const payment = {
        _id: paymentId,
        society: societyId,
        unitType: 'flat',
        flat: flatId,
        bill: billId,
        payer: new mongoose.Types.ObjectId(),
        paymentMethod: 'online',
        amount: 1800,
        status: 'initiated',
        gatewayOrderId: orderId,
        verification: {},
        $locals: {},
        async save() {},
      };
      const bill = {
        _id: billId,
        society: societyId,
        unitType: 'flat',
        flat: flatId,
        billNumber: 'BILL-202612-CRASH',
        totalAmount: 1800,
        chargeBreakdown: { parking: 300 },
        status: 'unpaid',
        async save() {},
      };

      let completionCalls = 0;
      let receiptCreateCalls = 0;
      mock.method(mongoose, 'startSession', async () => session);
      mock.method(Payment, 'findOne', (filter) => {
        if (filter.gatewayPaymentId) return queryResult(null);
        return queryResult(payment);
      });
      mock.method(Bill, 'findOne', () => queryResult(bill));
      mock.method(Receipt, 'create', async (docs) => {
        receiptCreateCalls += 1;
        return docs.map((d) => ({ ...d, _id: new mongoose.Types.ObjectId() }));
      });
      mock.method(AuditLog, 'create', async (docs) => docs);
      mock.method(RazorpayGateway, 'fetchOrder', async () => {
        completionCalls += 1;
        return { id: orderId, amount: 180000, currency: 'INR', status: 'paid' };
      });
      mock.method(RazorpayGateway, 'fetchPayment', async () => ({
        id: gatewayPaymentId,
        order_id: orderId,
        amount: 180000,
        currency: 'INR',
        status: 'captured',
      }));

      // 1. Retried webhook reclaims stale 'processing' event and completes payment once.
      const resRetry = createMockRes();
      await handleRazorpayWebhook(
        createSignedWebhookReq({ secret: webhookSecret, eventId, bodyObj }),
        resRetry,
        (err) => {
          throw err;
        }
      );
      assert.equal(resRetry.statusCode, 200);
      assert.deepEqual(resRetry.payload, { success: true, data: { accepted: true } });
      assert.equal(completionCalls, 1);
      assert.equal(receiptCreateCalls, 1);
      assert.equal(payment.status, 'completed');
      assert.equal(bill.status, 'paid');

      const stored = store.get(`razorpay:${eventId}`);
      assert.equal(stored.status, 'completed');
      assert.equal(stored.attemptCount, 2);
      assert.equal(stored.processingToken, null);

      // 2. Late stale worker trying to mark failed with old token is ignored cleanly.
      const staleMark = await financeService.markWebhookEvent({
        eventId,
        status: 'failed',
        failureMessage: 'late zombie',
        processingToken: staleToken,
      });
      assert.equal(staleMark.modifiedCount, 0);
      assert.equal(stored.status, 'completed');

      // 3. Subsequent duplicate webhook delivery returns 200 duplicate without reprocessing.
      const resDup = createMockRes();
      await handleRazorpayWebhook(
        createSignedWebhookReq({ secret: webhookSecret, eventId, bodyObj }),
        resDup,
        (err) => {
          throw err;
        }
      );
      assert.equal(resDup.statusCode, 200);
      assert.deepEqual(resDup.payload, {
        success: true,
        data: { accepted: true, duplicate: true },
      });
      assert.equal(completionCalls, 1);
      assert.equal(receiptCreateCalls, 1);
    } finally {
      mock.restoreAll();
      if (prevWebhookSecret === undefined) delete process.env.RAZORPAY_WEBHOOK_SECRET;
      else process.env.RAZORPAY_WEBHOOK_SECRET = prevWebhookSecret;
    }
  });
});

test('active in-flight webhook delivery returns 503 for retry and post-payment crash avoids duplicate completion or receipts', async () => {
  await withTestConfig(async () => {
    const prevWebhookSecret = process.env.RAZORPAY_WEBHOOK_SECRET;
    const webhookSecret = crypto.randomBytes(24).toString('hex');
    process.env.RAZORPAY_WEBHOOK_SECRET = webhookSecret;

    try {
      const eventId = 'evt_inflight_and_post_commit';
      const orderId = 'order_post_commit';
      const bodyObj = {
        event: 'order.paid',
        payload: {
          order: { entity: { id: orderId } },
          payment: { entity: { id: 'pay_post_commit', order_id: orderId } },
        },
      };
      const rawBody = Buffer.from(JSON.stringify(bodyObj), 'utf8');
      const payloadHash = crypto.createHash('sha256').update(rawBody).digest('hex');

      const recentStart = new Date(Date.now() - 10 * 1000);
      const store = installWebhookStoreMocks([
        {
          _id: new mongoose.Types.ObjectId(),
          provider: 'razorpay',
          eventId,
          eventType: 'order.paid',
          gatewayOrderId: orderId,
          payloadHash,
          status: 'processing',
          processingStartedAt: recentStart,
          processingToken: 'active-token',
          attemptCount: 1,
          createdAt: recentStart,
          updatedAt: recentStart,
        },
      ]);

      let paymentFindCalls = 0;
      let receiptCreateCalls = 0;
      const completedPayment = {
        _id: new mongoose.Types.ObjectId(),
        status: 'completed',
        gatewayOrderId: orderId,
        paymentMethod: 'online',
      };
      mock.method(Payment, 'findOne', async () => {
        paymentFindCalls += 1;
        return completedPayment;
      });
      mock.method(Receipt, 'create', async (docs) => {
        receiptCreateCalls += 1;
        return docs;
      });

      // Active in-flight delivery receives 503 instead of silently dropping with 200 duplicate.
      const resInFlight = createMockRes();
      await handleRazorpayWebhook(
        createSignedWebhookReq({ secret: webhookSecret, eventId, bodyObj }),
        resInFlight,
        (err) => {
          throw err;
        }
      );
      assert.equal(resInFlight.statusCode, 503);
      assert.equal(paymentFindCalls, 0);
      assert.equal(receiptCreateCalls, 0);

      // Simulate worker 1 having committed payment + receipts, then dying before markWebhookEvent.
      const doc = store.get(`razorpay:${eventId}`);
      doc.processingStartedAt = new Date(Date.now() - 10 * 60 * 1000);
      doc.updatedAt = doc.processingStartedAt;

      const resRecovered = createMockRes();
      await handleRazorpayWebhook(
        createSignedWebhookReq({ secret: webhookSecret, eventId, bodyObj }),
        resRecovered,
        (err) => {
          throw err;
        }
      );
      assert.equal(resRecovered.statusCode, 200);
      assert.deepEqual(resRecovered.payload, { success: true, data: { accepted: true } });
      assert.equal(paymentFindCalls, 1);
      assert.equal(receiptCreateCalls, 0);
      assert.equal(doc.status, 'completed');
      assert.equal(doc.attemptCount, 2);

      // Mismatched payload with the same eventId must fail with 409 rather than reclaiming.
      const tamperedBody = { ...bodyObj, event: 'payment.failed' };
      let nextErr;
      await handleRazorpayWebhook(
        createSignedWebhookReq({ secret: webhookSecret, eventId, bodyObj: tamperedBody }),
        createMockRes(),
        (err) => {
          nextErr = err;
        }
      );
      assert.equal(nextErr?.statusCode, 409);
    } finally {
      mock.restoreAll();
      if (prevWebhookSecret === undefined) delete process.env.RAZORPAY_WEBHOOK_SECRET;
      else process.env.RAZORPAY_WEBHOOK_SECRET = prevWebhookSecret;
    }
  });
});
