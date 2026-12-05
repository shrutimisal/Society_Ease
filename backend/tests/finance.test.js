const { test, describe, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');
const AppError = require('../src/utils/appError');
const Bill = require('../src/modules/bills/bill.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const {
  calculateBillCharges,
  generateBills,
} = require('../src/modules/finance/finance.service');
const Society = require('../src/modules/societies/society.model');
const Flat = require('../src/modules/flats/flat.model');
const AuditLog = require('../src/modules/audit/auditLog.model');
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
  test('generates maintenance bills for every flat', async () => {
    const societyId = new mongoose.Types.ObjectId();
    const actorId = new mongoose.Types.ObjectId();
    const flats = [
      {
        _id: new mongoose.Types.ObjectId(),
        society: societyId,
        wing: 'A',
        flatNumber: '101',
        areaSqFt: 800,
      },
      {
        _id: new mongoose.Types.ObjectId(),
        society: societyId,
        wing: 'A',
        flatNumber: '102',
        areaSqFt: 900,
      },
    ];
    let flatQuery;
    mock.method(Bill, 'exists', async () => null);
    mock.method(Society, 'findById', async () => ({
      maintenanceConfig: {
        maintenancePerSqFt: 2,
        dueDay: 28,
      },
    }));
    mock.method(Flat, 'find', (query) => {
      flatQuery = query;
      const cursor = {
        sort() {
          return cursor;
        },
        then(resolve, reject) {
          return Promise.resolve(flats).then(resolve, reject);
        },
      };
      return cursor;
    });
    mock.method(Bill, 'create', async (documents) =>
      documents.map((document) => ({
        ...document,
        _id: new mongoose.Types.ObjectId(),
        createdAt: new Date(),
      }))
    );
    mock.method(AuditLog, 'insertMany', async () => []);

    try {
      const bills = await generateBills({
        societyId,
        actorId,
        billingMonth: 12,
        billingYear: 2026,
      });
      assert.deepStrictEqual(flatQuery, { society: societyId });
      assert.strictEqual(bills.length, 2);
      assert.deepStrictEqual(
        bills.map((bill) => bill.flatId),
        flats.map((flat) => String(flat._id))
      );
    } finally {
      mock.restoreAll();
    }
  });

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

  test('validates supported maintenance choices and separately stored late and parking configuration', () => {
    assert.deepStrictEqual(validateMaintenanceConfigInput({
      maintenanceMethod: 'fixed_per_flat', fixedMonthlyAmount: 3000,
      parkingPerSlot: 500, paymentCycle: 'monthly', dueDay: 10,
      interestRate: 1.25, gracePeriodDays: 5,
    }), {
      maintenanceMethod: 'fixed_per_flat', fixedMonthlyAmount: 3000,
      parkingPerSlot: 500, paymentCycle: 'monthly', dueDay: 10,
      interestRate: 1.25, gracePeriodDays: 5,
    });
    assert.deepStrictEqual(validateMaintenanceConfigInput({
      maintenanceMethod: 'by_bhk', bhkRates: [{ bhkType: '1bhk', amount: 2000 }, { bhkType: '2BHK', amount: 3000 }],
    }).bhkRates, [{ bhkType: '1BHK', amount: 2000 }, { bhkType: '2BHK', amount: 3000 }]);
    assert.deepStrictEqual(validateMaintenanceConfigInput({ interestRate: 1000001, gracePeriodDays: 1000001 }), { interestRate: 1000001, gracePeriodDays: 1000001 });
    for (const invalid of [
      { maintenanceMethod: 'per_sq_ft' },
      { maintenanceMethod: 'fixed_per_flat', fixedMonthlyAmount: 0 },
      { maintenanceMethod: 'by_bhk', bhkRates: [{ bhkType: '1BHK', amount: 2 }, { bhkType: '1bhk', amount: 3 }] },
      { bhkRates: [{ bhkType: '1BHK', amount: -2 }] },
      { paymentCycle: 'quarterly' }, { parkingPerSlot: -1 },
      { interestRate: -1 }, { gracePeriodDays: 1.5 },
    ]) assert.throws(() => validateMaintenanceConfigInput(invalid), AppError);
  });

  test('calculates flat maintenance by fixed amount or configured BHK, with parking only for assigned slots', () => {
    const flat = { wing: 'A', flatNumber: '101', areaSqFt: 800, flatType: '2BHK', parkingNumber: null };
    const fixed = calculateBillCharges(flat, { maintenanceMethod: 'fixed_per_flat', fixedMonthlyAmount: 3000, parkingPerSlot: 500 });
    assert.strictEqual(fixed.chargeBreakdown.maintenance, 3000);
    assert.strictEqual(fixed.chargeBreakdown.parking, 0);
    const byBhk = calculateBillCharges({ ...flat, parkingNumber: 'P-01' }, { maintenanceMethod: 'by_bhk', bhkRates: [{ bhkType: '1BHK', amount: 2000 }, { bhkType: '2BHK', amount: 3200 }], parkingPerSlot: 500 });
    assert.strictEqual(byBhk.chargeBreakdown.maintenance, 3200);
    assert.strictEqual(byBhk.chargeBreakdown.parking, 500);
    assert.throws(() => calculateBillCharges({ ...flat, flatType: '4BHK' }, { maintenanceMethod: 'by_bhk', bhkRates: [{ bhkType: '2BHK', amount: 3200 }] }), /positive maintenance amount/);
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
