const { test, describe } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');
const AppError = require('../src/utils/appError');
const Bill = require('../src/modules/bills/bill.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const { calculateBillCharges } = require('../src/modules/finance/finance.service');
const {
  validateMaintenanceConfigInput,
  validateFlatChargeInput,
  validateBillGenerationInput,
  validateOfflinePaymentInput,
  validateVerificationInput,
  validateListQuery,
} = require('../src/modules/finance/finance.validation');
const { toPaymentDTO } = require('../src/modules/finance/finance.dto');

describe('[Unit] Finance API validation and calculation', () => {
  test('validates finite, non-negative financial configuration and safe due day', () => {
    assert.deepStrictEqual(
      validateMaintenanceConfigInput({
        maintenancePerSqFt: 2.5,
        parkingPerSlot: 500,
        dueDay: 15,
      }),
      { maintenancePerSqFt: 2.5, parkingPerSlot: 500, dueDay: 15 }
    );
    assert.throws(
      () => validateMaintenanceConfigInput({ maintenancePerSqFt: -1 }),
      AppError
    );
    assert.throws(
      () => validateMaintenanceConfigInput({ dueDay: 31 }),
      /dueDay/
    );
    assert.throws(
      () => validateMaintenanceConfigInput({ societyId: new mongoose.Types.ObjectId() }),
      /not allowed/
    );
  });

  test('rejects client-supplied bill amounts and validates billing cycle', () => {
    assert.deepStrictEqual(validateBillGenerationInput({
      billingMonth: 5,
      billingYear: 2027,
    }), { billingMonth: 5, billingYear: 2027 });
    assert.throws(
      () =>
        validateBillGenerationInput({
          billingMonth: 5,
          billingYear: 2027,
          totalAmount: 1,
        }),
      /not allowed/
    );
    assert.throws(
      () => validateBillGenerationInput({ billingMonth: 13, billingYear: 2027 }),
      /billingMonth/
    );
  });

  test('validates flat-specific charge overrides and supports clearing them', () => {
    assert.deepStrictEqual(
      validateFlatChargeInput({
        maintenanceRateOverride: 3.25,
        parkingChargeOverride: null,
      }),
      { maintenanceRateOverride: 3.25, parkingChargeOverride: null }
    );
    assert.throws(
      () => validateFlatChargeInput({ maintenanceRateOverride: -1 }),
      /non-negative/
    );
    assert.throws(
      () => validateFlatChargeInput({ totalAmount: 1 }),
      /not allowed/
    );
  });

  test('validates bill-scoped payment history filters', () => {
    const billId = new mongoose.Types.ObjectId().toString();
    assert.strictEqual(
      validateListQuery({ billId }, { statuses: ['completed'], billId: true })
        .billId,
      billId
    );
    assert.throws(
      () =>
        validateListQuery(
          { billId: 'invalid' },
          { statuses: ['completed'], billId: true }
        ),
      /billId/
    );
  });

  test('derives offline payment amount from the bill and requires non-cash reference', () => {
    assert.throws(
      () =>
        validateOfflinePaymentInput({
          offlineMode: 'upi',
          transactionReference: 'UTR123',
          amount: 1,
        }),
      /not allowed/
    );
    assert.throws(
      () => validateOfflinePaymentInput({ offlineMode: 'bank_transfer' }),
      /transactionReference/
    );
    assert.deepStrictEqual(
      validateOfflinePaymentInput({ offlineMode: 'cash' }),
      { offlineMode: 'cash', transactionReference: null }
    );
  });

  test('requires a rejection reason and disallows unrelated verification fields', () => {
    assert.throws(
      () => validateVerificationInput({ decision: 'reject' }),
      /rejectionReason/
    );
    assert.deepStrictEqual(
      validateVerificationInput({
        decision: 'reject',
        rejectionReason: 'Reference not found',
      }),
      { decision: 'reject', rejectionReason: 'Reference not found' }
    );
    assert.throws(
      () => validateVerificationInput({ decision: 'approve', status: 'completed' }),
      /not allowed/
    );
  });

  test('calculates server-owned charges and applies per-flat overrides', () => {
    const calculated = calculateBillCharges(
      {
        wing: 'A',
        flatNumber: '101',
        areaSqFt: 1000,
        parkingNumber: 'P-1',
        maintenanceRateOverride: 3,
        parkingChargeOverride: 650,
      },
      {
        maintenancePerSqFt: 2.5,
        parkingPerSlot: 500,
        waterPerSqFt: 0.2,
        sinkingFundPerSqFt: 0.1,
        repairFundPerSqFt: 0.05,
        otherPerFlat: 100,
      }
    );
    assert.deepStrictEqual(calculated.chargeBreakdown, {
      maintenance: 3000,
      water: 200,
      sinkingFund: 100,
      repairFund: 50,
      parking: 650,
      other: 100,
    });

    assert.strictEqual(calculated.totalAmount, 4100);
    assert.strictEqual(
      calculated.billingCalculationSnapshot.flatMaintenanceOverrideApplied,
      true
    );
    assert.strictEqual(
      calculated.billingCalculationSnapshot.flatParkingOverrideApplied,
      true
    );
  });

  test('never calculates parking charges for a flat without an allocated slot', () => {
    const calculated = calculateBillCharges(
      { wing: 'B', flatNumber: '202', areaSqFt: 700, parkingNumber: null },
      {
        maintenancePerSqFt: 2,
        parkingPerSlot: 500,
        waterPerSqFt: 0,
        sinkingFundPerSqFt: 0,
        repairFundPerSqFt: 0,
        otherPerFlat: 0,
      }
    );
    assert.strictEqual(calculated.chargeBreakdown.parking, 0);
    assert.strictEqual(calculated.totalAmount, 1400);
  });

  test('omits payer and gateway identifiers from payment response DTOs', () => {
    const payment = new mongoose.Types.ObjectId();
    const dto = toPaymentDTO({
      _id: payment,
      society: new mongoose.Types.ObjectId(),
      flat: new mongoose.Types.ObjectId(),
      bill: new mongoose.Types.ObjectId(),
      payer: new mongoose.Types.ObjectId(),
      gatewayOrderId: 'private-order-id',
      gatewayPaymentId: 'private-payment-id',
      paymentMethod: 'online',
      amount: 200,
      status: 'initiated',
      verification: {},
    });
    assert.strictEqual(dto.id, String(payment));
    assert.strictEqual(Object.hasOwn(dto, 'payer'), false);
    assert.strictEqual(Object.hasOwn(dto, 'gatewayOrderId'), false);
    assert.strictEqual(Object.hasOwn(dto, 'gatewayPaymentId'), false);
  });

  test('includes safe flat and bill labels when payment references are populated', () => {
    const dto = toPaymentDTO({
      _id: new mongoose.Types.ObjectId(),
      society: new mongoose.Types.ObjectId(),
      flat: {
        _id: new mongoose.Types.ObjectId(),
        wing: 'A',
        flatNumber: 'A-101',
      },
      bill: {
        _id: new mongoose.Types.ObjectId(),
        billNumber: 'BILL-202601-A101',
        billingMonth: 1,
        billingYear: 2026,
      },
      payer: new mongoose.Types.ObjectId(),
      paymentMethod: 'offline',
      amount: 200,
      status: 'pending_verification',
      verification: {},
    });
    assert.strictEqual(dto.flatNumber, 'A-101');
    assert.strictEqual(dto.billNumber, 'BILL-202601-A101');
  });
});

test('receipt charge type is required and constrained to issued receipt categories', async () => {
  const receipt = new Receipt({
    society: new mongoose.Types.ObjectId(),
    flat: new mongoose.Types.ObjectId(),
    bill: new mongoose.Types.ObjectId(),
    payment: new mongoose.Types.ObjectId(),
    receiptNumber: 'REC-CHARGE-TYPE',
    amountReceived: 100,
    paymentDate: new Date(),
  });
  let error;
  try {
    await receipt.validate();
  } catch (validationError) {
    error = validationError;
  }
  assert.ok(error?.errors.chargeType);

  const invalidType = new Receipt({
    society: new mongoose.Types.ObjectId(),
    flat: new mongoose.Types.ObjectId(),
    bill: new mongoose.Types.ObjectId(),
    payment: new mongoose.Types.ObjectId(),
    chargeType: 'combined',
    receiptNumber: 'REC-CHARGE-TYPE-INVALID',
    amountReceived: 100,
    paymentDate: new Date(),
  });
  await assert.rejects(() => invalidType.validate(), /chargeType/);
});

test('issued bill calculation and amount fields are immutable', () => {
  for (const field of ['chargeBreakdown', 'totalAmount', 'dueDate']) {
    assert.ok(Bill.IMMUTABLE_FIELDS.includes(field));
    assert.strictEqual(Bill.schema.path(field).options.immutable, true);
  }
});
