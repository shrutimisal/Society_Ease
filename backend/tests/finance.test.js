const { test, describe, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');
const AppError = require('../src/utils/appError');
const Bill = require('../src/modules/bills/bill.model');
const Payment = require('../src/modules/payments/payment.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const {
  calculateBillCharges,
  dashboard,
  generateBills,
  getBill,
  getFlat,
  getReceipt,
  listBills,
  listFlats,
  listPayments,
  listReceipts,
  submitOfflinePayment,
  verifyOfflinePayment,
} = require('../src/modules/finance/finance.service');
const Society = require('../src/modules/societies/society.model');
const Flat = require('../src/modules/flats/flat.model');
const Shop = require('../src/modules/shops/shop.model');
const AuditLog = require('../src/modules/audit/auditLog.model');
const {
  validateMaintenanceConfigInput,
  validateBillGenerationInput,
  validateOfflinePaymentInput,
  validateVerificationInput,
  validateListQuery,
} = require('../src/modules/finance/finance.validation');
const financeValidation = require('../src/modules/finance/finance.validation');
const financeRouter = require('../src/modules/finance/finance.routes');
const { toPaymentDTO } = require('../src/modules/finance/finance.dto');
const {
  requireRole,
  resolveDashboardRole,
  resolveSelectedRole,
  requireSocietyScope,
} = require('../src/middleware/societyAuth.middleware');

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
        maintenanceMethod: 'fixed_per_flat',
        fixedMonthlyAmount: 2400,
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

  test('validates finite, non-negative financial configuration, safe due day, and rejects removed area/flat rate fields', () => {
    assert.deepStrictEqual(
      validateMaintenanceConfigInput({
        maintenanceMethod: 'fixed_per_flat',
        fixedMonthlyAmount: 2400,
        parkingPerSlot: 500,
        dueDay: 15,
      }),
      {
        maintenanceMethod: 'fixed_per_flat',
        fixedMonthlyAmount: 2400,
        parkingPerSlot: 500,
        dueDay: 15,
      }
    );
    for (const removedField of [
      'maintenancePerSqFt',
      'waterPerSqFt',
      'sinkingFundPerSqFt',
      'repairFundPerSqFt',
      'otherPerFlat',
    ]) {
      assert.throws(
        () => validateMaintenanceConfigInput({ [removedField]: 2 }),
        /not allowed/
      );
    }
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

  test('removes per-flat rate override validation and route endpoint', () => {
    assert.strictEqual(financeValidation.FLAT_CHARGE_FIELDS, undefined);
    assert.strictEqual(financeValidation.validateFlatChargeInput, undefined);
    const hasFlatChargesRoute = financeRouter.stack.some(
      (layer) => layer.route?.path === '/flats/:flatId/charges'
    );
    assert.strictEqual(hasFlatChargesRoute, false);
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

  test('calculates server-owned charges with approved methods only and ignores legacy area/override values', () => {
    assert.throws(
      () =>
        calculateBillCharges(
          { wing: 'A', flatNumber: '101', areaSqFt: 1000, parkingNumber: 'P-1' },
          { parkingPerSlot: 500 }
        ),
      (error) => error instanceof AppError && error.statusCode === 409
    );

    const calculated = calculateBillCharges(
      {
        wing: 'A',
        flatNumber: '101',
        areaSqFt: 1000,
        flatType: '2BHK',
        parkingNumber: 'P-1',
        maintenanceRateOverride: 99,
        parkingChargeOverride: 999,
      },
      {
        maintenanceMethod: 'fixed_per_flat',
        fixedMonthlyAmount: 3000,
        parkingPerSlot: 500,
        dueDay: 10,
      }
    );
    assert.deepStrictEqual(calculated.chargeBreakdown, {
      maintenance: 3000,
      water: 0,
      sinkingFund: 0,
      repairFund: 0,
      parking: 500,
      other: 0,
    });

    assert.strictEqual(calculated.totalAmount, 3500);
    assert.strictEqual(
      calculated.billingCalculationSnapshot.flatMaintenanceOverrideApplied,
      undefined
    );
    assert.strictEqual(
      calculated.billingCalculationSnapshot.flatParkingOverrideApplied,
      undefined
    );
    assert.strictEqual(
      calculated.billingCalculationSnapshot.rates.maintenancePerSqFt,
      undefined
    );
  });

  test('never calculates parking charges for a flat without an allocated slot', () => {
    const calculated = calculateBillCharges(
      { wing: 'B', flatNumber: '202', areaSqFt: 700, flatType: '1BHK', parkingNumber: null },
      {
        maintenanceMethod: 'by_bhk',
        bhkRates: [{ bhkType: '1BHK', amount: 1800 }],
        parkingPerSlot: 500,
        dueDay: 10,
      }
    );
    assert.strictEqual(calculated.chargeBreakdown.parking, 0);
    assert.strictEqual(calculated.totalAmount, 1800);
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

  test('validates selected dashboard roles against the authenticated membership', async () => {
    const membership = {
      id: 'membership-1',
      role: 'treasurer',
      roles: ['resident', 'treasurer'],
      status: 'active',
    };
    const invoke = (role, flatId = undefined) => {
      const req = { membership, query: { role, flatId } };
      return new Promise((resolve, reject) => {
        const next = (error) => error ? reject(error) : resolve(req.dashboardMembership);
        resolveDashboardRole(req, {}, next);
      });
    };

    assert.strictEqual((await invoke('resident')).role, 'resident');
    assert.strictEqual((await invoke('resident', 'another-flat')).flatId, undefined);
    assert.strictEqual((await invoke('treasurer')).role, 'treasurer');
    await assert.rejects(() => invoke('secretary'), (error) => error.statusCode === 403);
    await assert.rejects(() => invoke(['resident', 'treasurer']), (error) => error.statusCode === 400);
  });

  test('resolves a multi-role Resident selection without trusting a flat query', async () => {
    const flatId = new mongoose.Types.ObjectId();
    const membership = {
      id: 'membership-1',
      role: 'treasurer',
      roles: ['resident', 'treasurer'],
      flatId: String(flatId),
      status: 'active',
    };
    const req = {
      membership,
      query: { role: 'resident', flatId: String(new mongoose.Types.ObjectId()) },
    };
    await new Promise((resolve, reject) => {
      resolveSelectedRole(req, {}, (error) => error ? reject(error) : resolve());
    });
    assert.strictEqual(req.effectiveMembership.role, 'resident');
    assert.strictEqual(req.effectiveMembership.flatId, String(flatId));
    assert.notStrictEqual(req.effectiveMembership.flatId, req.query.flatId);

    const missingRole = { membership, query: {} };
    await assert.rejects(
      () => new Promise((resolve, reject) => {
        resolveSelectedRole(missingRole, {}, (error) => error ? reject(error) : resolve());
      }),
      (error) => error.statusCode === 400,
    );

    const unauthorized = {
      membership,
      query: { role: 'secretary' },
    };
    await assert.rejects(
      () => new Promise((resolve, reject) => {
        resolveSelectedRole(unauthorized, {}, (error) => error ? reject(error) : resolve());
      }),
      (error) => error.statusCode === 403,
    );
  });

  test('uses the selected role for finance permissions and preserves society isolation', async () => {
    const membership = {
      role: 'treasurer',
      roles: ['resident', 'treasurer', 'secretary'],
      status: 'active',
    };
    const resolveRole = async (role) => {
      const req = { membership, query: { role } };
      await new Promise((resolve, reject) => {
        resolveSelectedRole(req, {}, (error) => error ? reject(error) : resolve());
      });
      return req;
    };
    const selectedResident = await resolveRole('resident');
    const residentWriteError = await new Promise((resolve) => {
      requireRole('treasurer')(selectedResident, {}, (error) => resolve(error || null));
    });
    assert.strictEqual(residentWriteError.statusCode, 403);

    const selectedTreasurer = await resolveRole('treasurer');
    let authorized = false;
    requireRole('treasurer')(selectedTreasurer, {}, (error) => {
      assert.ifError(error);
      authorized = true;
    });
    assert.strictEqual(authorized, true);

    const selectedSecretary = await resolveRole('secretary');
    const secretaryVerifyError = await new Promise((resolve) => {
      requireRole('treasurer')(selectedSecretary, {}, (error) => resolve(error || null));
    });
    assert.strictEqual(secretaryVerifyError.statusCode, 403);

    const otherSociety = new mongoose.Types.ObjectId();
    const scopeError = await new Promise((resolve) => {
      requireSocietyScope({
        societyId: String(new mongoose.Types.ObjectId()),
        membership,
        query: { societyId: String(otherSociety) },
        body: {},
      }, {}, (error) => resolve(error || null));
    });
    assert.strictEqual(scopeError.statusCode, 403);
  });

  test('selected Resident scope protects all finance reads and payment submission', async () => {
    const societyId = new mongoose.Types.ObjectId();
    const ownFlatId = new mongoose.Types.ObjectId();
    const otherFlatId = new mongoose.Types.ObjectId();
    const otherBillId = new mongoose.Types.ObjectId();
    const otherReceiptId = new mongoose.Types.ObjectId();
    const membership = {
      id: 'membership-a102',
      role: 'treasurer',
      roles: ['resident', 'treasurer'],
      flatId: String(ownFlatId),
      status: 'active',
    };
    const req = { membership, query: { role: 'resident' } };
    await new Promise((resolve, reject) => {
      resolveSelectedRole(req, {}, (error) => error ? reject(error) : resolve());
    });
    const effectiveMembership = req.effectiveMembership;
    const otherBill = { _id: otherBillId, society: societyId, flat: otherFlatId };
    const query = (items) => ({
      populate() { return this; },
      sort() { return this; },
      skip() { return this; },
      limit() { return Promise.resolve(items); },
      then(resolve, reject) { return Promise.resolve(items[0] ?? null).then(resolve, reject); },
    });
    const collectionQuery = (items) => ({
      populate() { return this; },
      sort() { return this; },
      skip() { return this; },
      limit() { return Promise.resolve(items); },
    });

    mock.method(Flat, 'find', (filter) => {
      assert.deepStrictEqual(filter, { society: societyId, _id: String(ownFlatId) });
      return { sort: () => Promise.resolve([]) };
    });
    mock.method(Flat, 'findOne', async (filter) => {
      assert.deepStrictEqual(filter, { _id: String(otherFlatId), society: societyId });
      return null;
    });
    mock.method(Bill, 'find', (filter) => {
      assert.deepStrictEqual(filter, { society: societyId, flat: null });
      return collectionQuery([]);
    });
    mock.method(Bill, 'countDocuments', async (filter) => {
      assert.deepStrictEqual(filter, { society: societyId, flat: null });
      return 0;
    });
    mock.method(Bill, 'findOne', (filter) => {
      assert.deepStrictEqual(filter, { _id: otherBillId, society: societyId });
      return query([otherBill]);
    });
    mock.method(Payment, 'find', (filter) => {
      assert.deepStrictEqual(filter, { society: societyId, flat: null });
      return collectionQuery([]);
    });
    mock.method(Payment, 'countDocuments', async (filter) => {
      assert.deepStrictEqual(filter, { society: societyId, flat: null });
      return 0;
    });
    mock.method(Receipt, 'find', (filter) => {
      assert.deepStrictEqual(filter, { society: societyId, flat: null });
      return collectionQuery([]);
    });
    mock.method(Receipt, 'countDocuments', async (filter) => {
      assert.deepStrictEqual(filter, { society: societyId, flat: null });
      return 0;
    });
    mock.method(Receipt, 'findOne', async (filter) => {
      assert.deepStrictEqual(filter, { _id: otherReceiptId, society: societyId });
      return { _id: otherReceiptId, society: societyId, flat: otherFlatId };
    });
    mock.method(Payment, 'exists', async () => {
      throw new Error('Payment checks must not run for another flat bill');
    });

    try {
      await listFlats({ societyId, membership: effectiveMembership });
      const filters = { page: 1, limit: 20, flatId: String(otherFlatId) };
      await listBills({ societyId, membership: effectiveMembership, filters });
      await listPayments({ societyId, membership: effectiveMembership, filters });
      await listReceipts({ societyId, membership: effectiveMembership, filters });
      await assert.rejects(
        () => getFlat({ societyId, flatId: otherFlatId, membership: effectiveMembership }),
        (error) => error.statusCode === 404,
      );
      await assert.rejects(
        () => getBill({ societyId, billId: otherBillId, membership: effectiveMembership }),
        (error) => error.statusCode === 404,
      );
      await assert.rejects(
        () => getReceipt({ societyId, receiptId: otherReceiptId, membership: effectiveMembership }),
        (error) => error.statusCode === 404,
      );
      await assert.rejects(
        () => submitOfflinePayment({
          societyId,
          billId: otherBillId,
          userId: new mongoose.Types.ObjectId(),
          membership: effectiveMembership,
          offlineMode: 'cash',
          transactionReference: null,
        }),
        (error) => error.statusCode === 404,
      );
    } finally {
      mock.restoreAll();
    }
  });

  test('a Secretary dashboard role does not grant Treasurer verification access', async () => {
    const middleware = requireRole('treasurer');
    const req = {
      membership: {
        role: 'secretary',
        roles: ['resident', 'secretary'],
        status: 'active',
      },
    };
    const error = await new Promise((resolve) => {
      middleware(req, {}, (nextError) => resolve(nextError || null));
    });
    assert.strictEqual(error.statusCode, 403);
  });

  test('a Treasurer cannot verify their own payment', async () => {
    const societyId = new mongoose.Types.ObjectId();
    const actorId = new mongoose.Types.ObjectId();
    const paymentId = new mongoose.Types.ObjectId();
    const session = {
      withTransaction: async (callback) => callback(),
      endSession: async () => {},
    };
    const payment = {
      _id: paymentId,
      society: societyId,
      payer: actorId,
      paymentMethod: 'offline',
      status: 'pending_verification',
      verification: {},
    };
    mock.method(mongoose, 'startSession', async () => session);
    mock.method(Payment, 'findOne', (filter) => {
      assert.deepStrictEqual(filter, {
        _id: String(paymentId),
        society: societyId,
        paymentMethod: 'offline',
      });
      return { session: () => Promise.resolve(payment) };
    });

    try {
      await assert.rejects(
        () => verifyOfflinePayment({
          societyId,
          paymentId: String(paymentId),
          actorId,
          decision: 'approve',
        }),
        (error) => error.statusCode === 403,
      );
      assert.strictEqual(payment.status, 'pending_verification');
    } finally {
      mock.restoreAll();
    }
  });

  test('resident dashboard aggregates only the authenticated membership flat', async () => {
    const societyId = new mongoose.Types.ObjectId();
    const flatId = new mongoose.Types.ObjectId();
    const userId = new mongoose.Types.ObjectId();
    const billId = new mongoose.Types.ObjectId();
    const flat = {
      _id: flatId,
      society: societyId,
      wing: 'A',
      flatNumber: '102',
      flatType: '1BHK',
      parkingNumber: 'A-P01',
    };
    const bill = {
      _id: billId,
      society: societyId,
      flat,
      billNumber: 'BILL-202611-A102',
      billingMonth: 11,
      billingYear: 2026,
      chargeBreakdown: { maintenance: 2000, parking: 500 },
      totalAmount: 2500,
      dueDate: new Date('2026-11-10T18:29:59.999Z'),
      status: 'overdue',
      billingCalculationSnapshot: {
        areaSqFt: 600,
        rates: {
          maintenanceMethod: 'by_bhk',
          fixedMonthlyAmount: null,
          bhkRates: [
            { bhkType: '1BHK', amount: 2000 },
            { bhkType: '2BHK', amount: 3000 },
          ],
          parkingPerSlot: 500,
          dueDay: 10,
          interestRate: null,
          gracePeriodDays: null,
        },
      },
    };
    let billMatch;
    let billPipeline;
    let paymentMatch;
    let paymentPipeline;
    const nextDueDate = new Date('2027-01-10T18:29:59.999Z');
    const query = (items) => ({
      populate() { return this; },
      sort() { return this; },
      limit() { return Promise.resolve(items); },
    });
    mock.method(Bill, 'aggregate', async (pipeline) => {
      billPipeline = pipeline;
      billMatch = pipeline[0].$match;
      return [{
        totals: [{
          count: 1,
          billedAmount: 2500,
          outstandingAmount: 2500,
          overdueCount: 1,
          overdueAmount: 2500,
        }],
        flatCompliance: [{
          billedFlats: 1,
          fullyPaidFlats: 0,
          flatsWithOutstanding: 1,
          overdueFlats: 1,
        }],
        nextDueDate: [{ dueDate: nextDueDate }],
      }];
    });
    mock.method(Payment, 'aggregate', async (pipeline) => {
      paymentPipeline = pipeline;
      paymentMatch = pipeline[0].$match;
      return [
        { _id: 'completed', count: 1, amount: 2000 },
        { _id: 'pending_verification', count: 1, amount: 2500 },
        { _id: 'rejected', count: 1, amount: 9000 },
      ];
    });
    mock.method(Bill, 'find', (match) => {
      assert.deepStrictEqual(match, { society: societyId, flat: flatId });
      return query([bill]);
    });
    mock.method(Payment, 'find', (match) => {
      assert.deepStrictEqual(match, {
        society: societyId,
        flat: flatId,
        status: { $in: ['initiated', 'pending_verification', 'completed', 'rejected', 'failed'] },
      });
      return query([]);
    });

    try {
      const result = await dashboard({
        societyId,
        membership: {
          role: 'resident',
          flatId: String(flatId),
          userId: String(userId),
        },
      });
      assert.deepStrictEqual(billMatch, { society: societyId, flat: flatId });
      const billFacets = billPipeline[1].$facet;
      assert.deepStrictEqual(billFacets.nextDueDate[0].$match.status, 'unpaid');
      assert.ok(billFacets.nextDueDate[0].$match.dueDate.$gte instanceof Date);
      assert.deepStrictEqual(billFacets.nextDueDate.slice(1), [
        { $sort: { dueDate: 1 } },
        { $limit: 1 },
        { $project: { _id: 0, dueDate: 1 } },
      ]);
      const outstandingExpression = billFacets.totals[0].$group.outstandingAmount.$sum;
      assert.deepStrictEqual(outstandingExpression.$cond[0], {
        $eq: ['$status', 'paid'],
      });
      assert.deepStrictEqual(paymentPipeline[0].$match.status.$in, [
        'completed',
        'pending_verification',
      ]);
      assert.deepStrictEqual(paymentMatch, {
        society: societyId,
        flat: flatId,
        status: { $in: ['completed', 'pending_verification'] },
        $or: [
          { status: 'completed' },
          { status: 'pending_verification', payer: userId },
        ],
      });
      const billLookup = paymentPipeline.find((stage) => stage.$lookup)?.$lookup;
      assert.strictEqual(billLookup.from, Bill.collection.name);
      assert.strictEqual(billLookup.let.paymentBill, '$bill');
      assert.strictEqual(billLookup.let.paymentFlat, '$flat');
      assert.strictEqual(billLookup.let.paymentSociety, '$society');
      assert.match(JSON.stringify(paymentPipeline), /linkedBill/);
      assert.strictEqual(result.role, 'resident');
      assert.strictEqual(result.bills.outstandingAmount, 2500);
      assert.strictEqual(result.bills.billedAmount, 2500);
      assert.strictEqual(result.bills.overdueAmount, 2500);
      assert.strictEqual(result.bills.nextDueDate, nextDueDate);
      assert.strictEqual(result.collections.completedAmount, 2000);
      assert.deepStrictEqual(result.pendingPaymentVerifications, {
        count: 1,
        amount: 2500,
      });
      assert.strictEqual(Object.hasOwn(result, 'flatCompliance'), false);
      assert.strictEqual(result.recentBills[0].flatId, String(flatId));
      assert.strictEqual(
        result.recentBills[0].billingCalculationSnapshot.rates.maintenanceMethod,
        'by_bhk'
      );
      assert.strictEqual(
        result.recentBills[0].billingCalculationSnapshot.rates.fixedMonthlyAmount,
        null
      );
      assert.deepStrictEqual(
        result.recentBills[0].billingCalculationSnapshot.rates.bhkRates,
        [
          { bhkType: '1BHK', amount: 2000 },
          { bhkType: '2BHK', amount: 3000 },
        ]
      );
    } finally {
      mock.restoreAll();
    }
  });

  test('Treasurer and Secretary dashboards use society totals and distinct-flat compliance', async () => {
    const societyId = new mongoose.Types.ObjectId();
    const query = (items) => ({
      populate() { return this; },
      sort() { return this; },
      limit() { return Promise.resolve(items); },
    });
    let billMatch;
    let paymentMatch;
    mock.method(Bill, 'aggregate', async (pipeline) => {
      billMatch = pipeline[0].$match;
      return [{
        totals: [{
          count: 12,
          billedAmount: 34000,
          outstandingAmount: 34000,
          overdueCount: 12,
          overdueAmount: 34000,
        }],
        flatCompliance: [{
          billedFlats: 12,
          fullyPaidFlats: 0,
          flatsWithOutstanding: 12,
          overdueFlats: 12,
        }],
      }];
    });
    mock.method(Payment, 'aggregate', async (pipeline) => {
      paymentMatch = pipeline[0].$match;
      return [
        { _id: 'completed', count: 2, amount: 5000 },
        { _id: 'pending_verification', count: 1, amount: 2500 },
      ];
    });
    mock.method(Flat, 'countDocuments', async (match) => {
      assert.deepStrictEqual(match, { society: societyId });
      return 12;
    });
    mock.method(Shop, 'countDocuments', async (match) => {
      assert.deepStrictEqual(match.society, societyId);
      return 0;
    });
    mock.method(Bill, 'find', (match) => {
      assert.deepStrictEqual(match, { society: societyId });
      return query([]);
    });
    mock.method(Payment, 'find', (match) => {
      assert.deepStrictEqual(match.society, societyId);
      assert.strictEqual(match.flat, undefined);
      return query([]);
    });

    try {
      for (const role of ['treasurer', 'secretary']) {
        const result = await dashboard({ societyId, membership: { role } });
        assert.strictEqual(result.role, role);
        assert.strictEqual(result.bills.outstandingAmount, 34000);
        assert.strictEqual(result.collections.completedAmount, 5000);
        assert.deepStrictEqual(result.pendingPaymentVerifications, {
          count: 1,
          amount: 2500,
        });
        assert.deepStrictEqual(result.flatCompliance, {
          billedFlats: 12,
          fullyPaidFlats: 0,
          flatsWithOutstanding: 12,
          overdueFlats: 12,
        });
      }
      assert.deepStrictEqual(billMatch, { society: societyId });
      assert.deepStrictEqual(paymentMatch, {
        society: societyId,
        status: { $in: ['completed', 'pending_verification'] },
      });
    } finally {
      mock.restoreAll();
    }
  });

  test('resident dashboard returns zero summaries and no next due date without eligible bills', async () => {
    const societyId = new mongoose.Types.ObjectId();
    const flatId = new mongoose.Types.ObjectId();
    const userId = new mongoose.Types.ObjectId();
    const query = (items) => ({
      populate() { return this; },
      sort() { return this; },
      limit() { return Promise.resolve(items); },
    });
    mock.method(Bill, 'aggregate', async () => [{
      totals: [],
      nextDueDate: [],
      flatCompliance: [],
    }]);
    mock.method(Payment, 'aggregate', async () => []);
    mock.method(Bill, 'find', () => query([]));
    mock.method(Payment, 'find', () => query([]));

    try {
      const result = await dashboard({
        societyId,
        membership: {
          role: 'resident',
          flatId: String(flatId),
          userId: String(userId),
        },
      });
      assert.deepStrictEqual(result.bills, {
        count: 0,
        billedAmount: 0,
        outstandingAmount: 0,
        overdueCount: 0,
        overdueAmount: 0,
        nextDueDate: null,
      });
      assert.deepStrictEqual(result.collections, { completedAmount: 0 });
      assert.deepStrictEqual(result.pendingPaymentVerifications, {
        count: 0,
        amount: 0,
      });
    } finally {
      mock.restoreAll();
    }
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
