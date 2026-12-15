const { test, describe } = require('node:test');
const assert = require('node:assert');
const mongoose = require('mongoose');

const Bill = require('../src/modules/bills/bill.model');
const Payment = require('../src/modules/payments/payment.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const AuditLog = require('../src/modules/audit/auditLog.model');
const PaymentWebhookEvent = require('../src/modules/payments/paymentWebhookEvent.model');

// Helper to run doc.validate() without deprecated validateSync()
const validateDoc = async (doc) => {
  try {
    await doc.validate();
    return null;
  } catch (err) {
    return err;
  }
};

describe('[Unit] Bill Model Tests', () => {
  const societyId = new mongoose.Types.ObjectId();
  const flatId = new mongoose.Types.ObjectId();

  test('validates successfully with all required fields', async () => {
    const bill = new Bill({
      society: societyId,
      flat: flatId,
      billingMonth: 11,
      billingYear: 2026,
      billNumber: 'BILL-202611-A101',
      chargeBreakdown: {
        maintenance: 2500,
        water: 300,
        sinkingFund: 200,
        repairFund: 150,
        parking: 500,
        other: 0,
      },
      totalAmount: 3650,
      dueDate: new Date('2026-12-10'),
      billingCalculationSnapshot: {
        baseRatePerSqFt: 2.5,
        areaSqFt: 1000,
        fixedCharges: 1150,
      },
    });

    const error = await validateDoc(bill);
    assert.strictEqual(error, null);
    assert.strictEqual(bill.status, 'unpaid');
    assert.strictEqual(bill.chargeBreakdown.maintenance, 2500);
    assert.strictEqual(bill.totalAmount, 3650);
  });

  test('fails validation when required fields or billingCalculationSnapshot are missing/empty', async () => {
    const bill = new Bill({});
    const error = await validateDoc(bill);

    assert.ok(error);
    assert.ok(error.errors.society);
    assert.ok(error.errors.flat);
    assert.ok(error.errors.billingMonth);
    assert.ok(error.errors.billingYear);
    assert.ok(error.errors.billNumber);
    assert.ok(error.errors.totalAmount);
    assert.ok(error.errors.dueDate);
    assert.ok(error.errors.billingCalculationSnapshot);

    // Empty object snapshot must also fail validation
    const emptySnapshotBill = new Bill({
      society: societyId,
      flat: flatId,
      billingMonth: 11,
      billingYear: 2026,
      billNumber: 'BILL-EMPTY-SNAP',
      totalAmount: 1000,
      dueDate: new Date(),
      billingCalculationSnapshot: {},
    });
    const emptySnapErr = await validateDoc(emptySnapshotBill);
    assert.ok(emptySnapErr);
    assert.ok(emptySnapErr.errors.billingCalculationSnapshot);
  });

  test('enforces integer billingMonth/Year, non-negative amounts, and status enums', async () => {
    const bill = new Bill({
      society: societyId,
      flat: flatId,
      billingMonth: 13,
      billingYear: 1999,
      billNumber: '  BILL-001  ',
      chargeBreakdown: {
        maintenance: -100,
      },
      totalAmount: -50,
      dueDate: new Date(),
      billingCalculationSnapshot: { rate: 2 },
      status: 'partially_paid',
    });

    assert.strictEqual(bill.billNumber, 'BILL-001');
    const error = await validateDoc(bill);
    assert.ok(error);
    assert.ok(error.errors.billingMonth);
    assert.ok(error.errors.billingYear);
    assert.ok(error.errors['chargeBreakdown.maintenance']);
    assert.ok(error.errors.totalAmount);
    assert.ok(error.errors.status);

    // Fractional billingMonth / billingYear inside numeric bounds must fail integer validation
    const floatBill = new Bill({
      society: societyId,
      flat: flatId,
      billingMonth: 5.5,
      billingYear: 2026.5,
      billNumber: 'BILL-FLOAT',
      totalAmount: 1000,
      dueDate: new Date(),
      billingCalculationSnapshot: { rate: 2 },
    });
    const floatErr = await validateDoc(floatBill);
    assert.ok(floatErr);
    assert.ok(floatErr.errors.billingMonth);
    assert.ok(floatErr.errors.billingYear);
  });

  test('verifies references and all Bill indexes', () => {
    assert.strictEqual(Bill.schema.path('society').instance, 'ObjectId');
    assert.strictEqual(Bill.schema.path('society').options.ref, 'Society');
    assert.strictEqual(Bill.schema.path('flat').instance, 'ObjectId');
    assert.strictEqual(Bill.schema.path('flat').options.ref, 'Flat');

    const indexes = Bill.schema.indexes();

    const billNumberIndex = indexes.find(
      ([fields]) => fields.society === 1 && fields.billNumber === 1
    );
    assert.ok(billNumberIndex);
    assert.strictEqual(billNumberIndex[1].unique, true);

    const cycleIndex = indexes.find(
      ([fields]) =>
        fields.society === 1 &&
        fields.flat === 1 &&
        fields.billingYear === 1 &&
        fields.billingMonth === 1
    );
    assert.ok(cycleIndex);
    assert.strictEqual(cycleIndex[1].unique, true);

    const societyStatusDueIndex = indexes.find(
      ([fields]) =>
        fields.society === 1 && fields.status === 1 && fields.dueDate === 1
    );
    assert.ok(societyStatusDueIndex);

    const flatHistoryIndex = indexes.find(
      ([fields]) =>
        fields.flat === 1 &&
        fields.status === 1 &&
        fields.billingYear === -1 &&
        fields.billingMonth === -1
    );
    assert.ok(flatHistoryIndex);
  });

  test('enforces snapshot and immutable field protection via actual save() and query-update middleware', async () => {
    const bill = new Bill({
      society: societyId,
      flat: flatId,
      billingMonth: 11,
      billingYear: 2026,
      billNumber: 'BILL-SNAPSHOT-TEST',
      totalAmount: 3000,
      dueDate: new Date(),
      billingCalculationSnapshot: { initial: true, baseRate: 3 },
    });

    // 1. Existing hydrated document save() exercises actual pre('save') middleware
    const savedBill = Bill.hydrate(bill.toObject());
    savedBill.billingCalculationSnapshot = { modified: true };
    savedBill.markModified('billingCalculationSnapshot');

    await assert.rejects(
      () => savedBill.save(),
      /billingCalculationSnapshot.*immutable/
    );

    // 2. findOneAndUpdate with $set and dotted paths
    await assert.rejects(
      () =>
        Bill.findOneAndUpdate(
          { _id: bill._id },
          { $set: { 'billingCalculationSnapshot.baseRate': 99 } }
        ),
      /billingCalculationSnapshot.*immutable/
    );

    // 3. findByIdAndUpdate with $unset
    await assert.rejects(
      () =>
        Bill.findByIdAndUpdate(bill._id, {
          $unset: { billingCalculationSnapshot: 1 },
        }),
      /billingCalculationSnapshot.*immutable/
    );

    // 4. updateOne with implicit $set and $rename on immutable fields
    await assert.rejects(
      () => Bill.updateOne({ _id: bill._id }, { billNumber: 'BILL-TAMPERED' }),
      /billNumber.*immutable/
    );
    await assert.rejects(
      () =>
        Bill.updateOne(
          { _id: bill._id },
          { $rename: { billingMonth: 'otherField' } }
        ),
      /billingMonth.*immutable/
    );

    // 5. updateMany protecting society/flat/billingYear
    await assert.rejects(
      () =>
        Bill.updateMany(
          { society: societyId },
          { $set: { billingYear: 2030 } }
        ),
      /billingYear.*immutable/
    );

    // 6. replaceOne is blocked completely
    await assert.rejects(
      () => Bill.replaceOne({ _id: bill._id }, { totalAmount: 1 }),
      /replaceOne is not permitted/
    );

    await assert.rejects(
      () => Bill.updateOne({ _id: bill._id }, { $set: { totalAmount: 1 } }),
      /totalAmount.*immutable/
    );
    await assert.rejects(
      () =>
        Bill.updateOne(
          { _id: bill._id },
          { $set: { 'chargeBreakdown.parking': 1 } }
        ),
      /chargeBreakdown.*immutable/
    );
  });
});

describe('[Unit] Payment Model Tests', () => {
  const societyId = new mongoose.Types.ObjectId();
  const flatId = new mongoose.Types.ObjectId();
  const billId = new mongoose.Types.ObjectId();
  const payerId = new mongoose.Types.ObjectId();
  const treasurerId = new mongoose.Types.ObjectId();

  test('validates successfully with valid fields and defaults status based on method', async () => {
    const offlinePayment = new Payment({
      society: societyId,
      flat: flatId,
      bill: billId,
      payer: payerId,
      paymentMethod: 'offline',
      offlineMode: 'upi',
      amount: 3650,
      transactionReference: 'UTR1234567890',
    });

    const offlineError = await validateDoc(offlinePayment);
    assert.strictEqual(offlineError, null);
    assert.strictEqual(offlinePayment.status, 'pending_verification');

    const onlinePayment = new Payment({
      society: societyId,
      flat: flatId,
      bill: billId,
      payer: payerId,
      paymentMethod: 'online',
      amount: 3650,
      gatewayOrderId: 'order_xyz123',
    });

    const onlineError = await validateDoc(onlinePayment);
    assert.strictEqual(onlineError, null);
    assert.strictEqual(onlinePayment.status, 'initiated');
  });

  test('requires transactionReference for non-cash offline payments and allows cash without reference', async () => {
    const missingRefOffline = new Payment({
      society: societyId,
      flat: flatId,
      bill: billId,
      payer: payerId,
      paymentMethod: 'offline',
      offlineMode: 'bank_transfer',
      amount: 3650,
    });
    const missingRefErr = await validateDoc(missingRefOffline);
    assert.ok(missingRefErr);
    assert.ok(missingRefErr.errors.transactionReference);

    const cashPayment = new Payment({
      society: societyId,
      flat: flatId,
      bill: billId,
      payer: payerId,
      paymentMethod: 'offline',
      offlineMode: 'cash',
      amount: 3650,
    });
    const cashErr = await validateDoc(cashPayment);
    assert.strictEqual(cashErr, null);
    assert.strictEqual(cashPayment.transactionReference, null);
    assert.strictEqual(cashPayment.status, 'pending_verification');
  });

  test('prevents creating payments with arbitrary initial statuses', async () => {
    for (const invalidOfflineStatus of [
      'completed',
      'initiated',
      'rejected',
      'failed',
    ]) {
      const p = new Payment({
        society: societyId,
        flat: flatId,
        bill: billId,
        payer: payerId,
        paymentMethod: 'offline',
        offlineMode: 'upi',
        transactionReference: 'UTR111',
        amount: 3650,
        status: invalidOfflineStatus,
      });
      const err = await validateDoc(p);
      assert.ok(
        err && err.errors.status,
        `Expected offline initial status "${invalidOfflineStatus}" to be rejected`
      );
    }

    for (const invalidOnlineStatus of [
      'pending_verification',
      'completed',
      'rejected',
      'failed',
    ]) {
      const p = new Payment({
        society: societyId,
        flat: flatId,
        bill: billId,
        payer: payerId,
        paymentMethod: 'online',
        amount: 3650,
        status: invalidOnlineStatus,
      });
      const err = await validateDoc(p);
      assert.ok(
        err && err.errors.status,
        `Expected online initial status "${invalidOnlineStatus}" to be rejected`
      );
    }
  });

  test('fails validation when required fields are missing or amount is invalid', async () => {
    const payment = new Payment({
      amount: 0,
      paymentMethod: 'crypto',
    });
    const error = await validateDoc(payment);

    assert.ok(error);
    assert.ok(error.errors.society);
    assert.ok(error.errors.flat);
    assert.ok(error.errors.bill);
    assert.ok(error.errors.payer);
    assert.ok(error.errors.paymentMethod);
    assert.ok(error.errors.amount);
  });

  test('blocks manual verification on online payments via validation and query updates', async () => {
    // 1. Document validation check
    const onlinePayment = new Payment({
      society: societyId,
      flat: flatId,
      bill: billId,
      payer: payerId,
      paymentMethod: 'online',
      amount: 3650,
      verification: {
        verifiedBy: treasurerId,
        verificationDate: new Date(),
      },
    });

    const error = await validateDoc(onlinePayment);
    assert.ok(error);
    assert.ok(error.errors['verification.verifiedBy']);

    // 2. Query update bypass attempts
    await assert.rejects(
      () =>
        Payment.findOneAndUpdate(
          { _id: new mongoose.Types.ObjectId(), paymentMethod: 'online' },
          {
            $set: {
              status: 'completed',
              'verification.verifiedBy': treasurerId,
              'verification.verificationDate': new Date(),
            },
          }
        ),
      /Online payments cannot receive manual verification/
    );

    // 3. Query update omitting paymentMethod: 'offline' filter is also blocked
    await assert.rejects(
      () =>
        Payment.updateOne(
          { _id: new mongoose.Types.ObjectId() },
          {
            $set: {
              status: 'completed',
              'verification.verifiedBy': treasurerId,
              'verification.verificationDate': new Date(),
            },
          }
        ),
      /must explicitly filter paymentMethod: "offline"/
    );

    // 4. Online completion without gatewayOrderId / gatewayPaymentId is blocked
    onlinePayment.verification = {};
    onlinePayment.isNew = false;
    onlinePayment.status = 'completed';
    const gatewayErr = await validateDoc(onlinePayment);
    assert.ok(gatewayErr);
    assert.ok(gatewayErr.errors.gatewayOrderId);
    assert.ok(gatewayErr.errors.gatewayPaymentId);

    await assert.rejects(
      () =>
        Payment.findOneAndUpdate(
          { _id: new mongoose.Types.ObjectId(), paymentMethod: 'online' },
          { $set: { status: 'completed' } }
        ),
      /requires gatewayOrderId and gatewayPaymentId/
    );
  });

  test('allows Treasurer approval transition on existing offline payments', async () => {
    const offlinePayment = new Payment({
      society: societyId,
      flat: flatId,
      bill: billId,
      payer: payerId,
      paymentMethod: 'offline',
      offlineMode: 'upi',
      amount: 3650,
      transactionReference: 'UTR9988776655',
    });

    // Simulate transitioning existing pending_verification payment to completed
    offlinePayment.isNew = false;
    offlinePayment.status = 'completed';
    offlinePayment.verification = {
      verifiedBy: treasurerId,
      verificationDate: new Date(),
    };

    const error = await validateDoc(offlinePayment);
    assert.strictEqual(error, null);
    assert.strictEqual(
      offlinePayment.verification.verifiedBy.toString(),
      treasurerId.toString()
    );
  });

  test('verifies references and all Payment indexes including partial unique indexes', () => {
    assert.strictEqual(Payment.schema.path('society').instance, 'ObjectId');
    assert.strictEqual(Payment.schema.path('flat').instance, 'ObjectId');
    assert.strictEqual(Payment.schema.path('bill').instance, 'ObjectId');
    assert.strictEqual(Payment.schema.path('payer').instance, 'ObjectId');

    const indexes = Payment.schema.indexes();

    // Partial unique index on completed payment per bill
    const completedBillIdx = indexes.find(
      ([fields, opts]) =>
        fields.bill === 1 &&
        opts.unique === true &&
        opts.partialFilterExpression?.status === 'completed'
    );
    assert.ok(completedBillIdx);

    // Partial unique index on society + transactionReference excluding null (cash)
    const utrIdx = indexes.find(
      ([fields]) =>
        fields.society === 1 && fields.transactionReference === 1
    );
    assert.ok(utrIdx);
    assert.strictEqual(utrIdx[1].unique, true);
    assert.deepStrictEqual(utrIdx[1].partialFilterExpression, {
      paymentMethod: 'offline',
      transactionReference: { $type: 'string' },
      status: { $in: ['pending_verification', 'completed'] },
    });

    // Partial unique index on gatewayOrderId
    const gatewayOrderIdx = indexes.find(
      ([fields]) => fields.gatewayOrderId === 1
    );
    assert.ok(gatewayOrderIdx);
    assert.strictEqual(gatewayOrderIdx[1].unique, true);

    assert.ok(
      indexes.find(
        ([fields]) => fields.society === 1 && fields.createdAt === -1
      )
    );
    assert.ok(
      indexes.find(
        ([fields]) =>
          fields.society === 1 &&
          fields.status === 1 &&
          fields.createdAt === -1
      )
    );
    assert.ok(
      indexes.find(([fields]) => fields.flat === 1 && fields.createdAt === -1)
    );
    assert.ok(
      indexes.find(([fields]) => fields.payer === 1 && fields.createdAt === -1)
    );
  });
});

describe('[Unit] Receipt Model Tests', () => {
  const societyId = new mongoose.Types.ObjectId();
  const flatId = new mongoose.Types.ObjectId();
  const billId = new mongoose.Types.ObjectId();
  const paymentId = new mongoose.Types.ObjectId();

  test('validates successfully with all required fields', async () => {
    const receipt = new Receipt({
      society: societyId,
      flat: flatId,
      bill: billId,
      payment: paymentId,
      chargeType: 'maintenance',
      receiptNumber: 'REC-202611-0001',
      amountReceived: 3650,
      paymentDate: new Date('2026-11-20'),
    });

    const error = await validateDoc(receipt);
    assert.strictEqual(error, null);
    assert.strictEqual(receipt.receiptNumber, 'REC-202611-0001');
    assert.strictEqual(receipt.amountReceived, 3650);
    assert.ok(receipt.issuedAt);
  });

  test('fails validation when required fields are missing', async () => {
    const receipt = new Receipt({});
    const error = await validateDoc(receipt);

    assert.ok(error);
    assert.ok(error.errors.society);
    assert.ok(error.errors.flat);
    assert.ok(error.errors.bill);
    assert.ok(error.errors.payment);
    assert.ok(error.errors.receiptNumber);
    assert.ok(error.errors.amountReceived);
    assert.ok(error.errors.paymentDate);
  });

  test('prevents modifications and deletions of issued receipts', async () => {
    const receipt = new Receipt({
      society: societyId,
      flat: flatId,
      bill: billId,
      payment: paymentId,
      chargeType: 'maintenance',
      receiptNumber: 'REC-IMMUTABLE',
      amountReceived: 3650,
      paymentDate: new Date('2026-11-20'),
    });
    receipt.isNew = false;
    receipt.amountReceived = 1;

    await assert.rejects(() => receipt.save(), /immutable and cannot be modified/);
    await assert.rejects(
      () => receipt.deleteOne(),
      /immutable and cannot be deleted/
    );
    await assert.rejects(
      () =>
        Receipt.findOneAndUpdate(
          { _id: receipt._id },
          { $set: { amountReceived: 1 } }
        ),
      /immutable and cannot be modified/
    );
    await assert.rejects(
      () => Receipt.deleteOne({ _id: receipt._id }),
      /immutable and cannot be deleted/
    );
  });

  test('verifies unique receipt numbers, typed receipt references, and query indexes', () => {
    assert.strictEqual(Receipt.schema.path('bill').options.unique, undefined);
    assert.strictEqual(Receipt.schema.path('payment').options.unique, undefined);

    const indexes = Receipt.schema.indexes();
    const chargeTypeUniqueIdx = indexes.find(
      ([fields]) =>
        fields.bill === 1 &&
        fields.payment === 1 &&
        fields.chargeType === 1
    );
    assert.ok(chargeTypeUniqueIdx);
    assert.strictEqual(chargeTypeUniqueIdx[1].unique, true);
    assert.strictEqual(
      chargeTypeUniqueIdx[1].name,
      'bill_payment_charge_type_unique'
    );
    const societyReceiptIdx = indexes.find(
      ([fields]) => fields.society === 1 && fields.receiptNumber === 1
    );
    assert.ok(societyReceiptIdx);
    assert.strictEqual(societyReceiptIdx[1].unique, true);

    assert.ok(
      indexes.find(
        ([fields]) =>
          fields.society === 1 && fields.flat === 1 && fields.issuedAt === -1
      )
    );
    assert.ok(
      indexes.find(([fields]) => fields.society === 1 && fields.issuedAt === -1)
    );

    const nonUniquePaymentIdx = indexes.find(
      ([fields]) =>
        fields.payment === 1 && Object.keys(fields).length === 1
    );
    assert.ok(nonUniquePaymentIdx);
    assert.notStrictEqual(nonUniquePaymentIdx[1].unique, true);

    const webhookIndexes = PaymentWebhookEvent.schema.indexes();
    assert.ok(
      webhookIndexes.find(
        ([fields, opts]) =>
          fields.provider === 1 &&
          fields.eventId === 1 &&
          opts.unique === true &&
          opts.name === 'payment_webhook_event_unique'
      )
    );
    assert.ok(
      webhookIndexes.find(
        ([fields]) => fields.status === 1 && fields.processingStartedAt === 1
      )
    );
    assert.ok(PaymentWebhookEvent.schema.path('processingStartedAt'));
    assert.ok(PaymentWebhookEvent.schema.path('processingToken'));
    assert.ok(PaymentWebhookEvent.schema.path('attemptCount'));
  });
});

describe('[Unit] AuditLog Model Tests', () => {
  const societyId = new mongoose.Types.ObjectId();
  const actorId = new mongoose.Types.ObjectId();
  const entityId = new mongoose.Types.ObjectId();

  test('validates successfully with standardized enums and trims strings', async () => {
    const auditLog = new AuditLog({
      society: societyId,
      actor: actorId,
      action: '  PAYMENT_VERIFIED  ',
      entityType: '  Payment  ',
      entityId: entityId,
      metadata: {
        previousStatus: 'pending_verification',
        newStatus: 'completed',
        amount: 3650,
      },
    });

    const error = await validateDoc(auditLog);
    assert.strictEqual(error, null);
    assert.strictEqual(auditLog.action, 'PAYMENT_VERIFIED');
    assert.strictEqual(auditLog.entityType, 'Payment');
    assert.strictEqual(auditLog.metadata.newStatus, 'completed');
    assert.strictEqual(AuditLog.schema.path('updatedAt'), undefined);
  });

  test('rejects invalid action/entityType enums and sensitive keys in metadata', async () => {
    const invalidEnumLog = new AuditLog({
      society: societyId,
      actor: actorId,
      action: 'ARBITRARY_ACTION',
      entityType: 'UnknownModel',
      entityId,
    });
    const enumErr = await validateDoc(invalidEnumLog);
    assert.ok(enumErr);
    assert.ok(enumErr.errors.action);
    assert.ok(enumErr.errors.entityType);

    const leakyLog = new AuditLog({
      society: societyId,
      actor: actorId,
      action: 'USER_LOGIN',
      entityType: 'User',
      entityId,
      metadata: {
        nested: {
          accessToken: 'jwt-secret',
        },
      },
    });
    const secretErr = await validateDoc(leakyLog);
    assert.ok(secretErr);
    assert.ok(secretErr.errors.metadata);
  });

  test('prevents modifications and deletions of audit logs', async () => {
    const log = AuditLog.hydrate(
      new AuditLog({
        society: societyId,
        actor: actorId,
        action: 'BILL_GENERATED',
        entityType: 'Bill',
        entityId,
      }).toObject()
    );

    await assert.rejects(() => log.save(), /immutable and cannot be modified/);
    await assert.rejects(() => log.deleteOne(), /immutable and cannot be deleted/);
    await assert.rejects(
      () => AuditLog.updateOne({ _id: log._id }, { $set: { action: 'USER_LOGIN' } }),
      /immutable and cannot be modified/
    );
    await assert.rejects(
      () => AuditLog.findOneAndDelete({ _id: log._id }),
      /immutable and cannot be deleted/
    );
  });

  test('fails validation when required fields are missing and verifies query indexes', async () => {
    const auditLog = new AuditLog({});
    const error = await validateDoc(auditLog);

    assert.ok(error);
    assert.ok(error.errors.society);
    assert.ok(error.errors.actor);
    assert.ok(error.errors.action);
    assert.ok(error.errors.entityType);
    assert.ok(error.errors.entityId);

    const indexes = AuditLog.schema.indexes();
    assert.ok(
      indexes.find(([fields]) => fields.society === 1 && fields.createdAt === -1)
    );
    assert.ok(
      indexes.find(
        ([fields]) =>
          fields.society === 1 &&
          fields.entityType === 1 &&
          fields.createdAt === -1
      )
    );
    assert.ok(
      indexes.find(
        ([fields]) =>
          fields.society === 1 && fields.actor === 1 && fields.createdAt === -1
      )
    );
    assert.ok(
      indexes.find(
        ([fields]) => fields.entityType === 1 && fields.entityId === 1
      )
    );
  });
});
