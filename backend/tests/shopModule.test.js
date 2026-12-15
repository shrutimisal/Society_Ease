const { test, describe, afterEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

process.env.JWT_SECRET =
  process.env.JWT_SECRET || 'test-only-super-secret-key-with-32-plus-chars';
process.env.RAZORPAY_KEY_ID =
  process.env.RAZORPAY_KEY_ID || 'rzp_test_shop_unit_key';
process.env.RAZORPAY_KEY_SECRET =
  process.env.RAZORPAY_KEY_SECRET || 'rzp_test_shop_unit_secret_12345';

const AppError = require('../src/utils/appError');
const Society = require('../src/modules/societies/society.model');
const Flat = require('../src/modules/flats/flat.model');
const Shop = require('../src/modules/shops/shop.model');
const ShopProfile = require('../src/modules/shops/shopProfile.model');
const ResidentProfile = require('../src/modules/residentProfiles/residentProfile.model');
const User = require('../src/modules/users/user.model');
const Membership = require('../src/modules/memberships/membership.model');
const Bill = require('../src/modules/bills/bill.model');
const Payment = require('../src/modules/payments/payment.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const AuditLog = require('../src/modules/audit/auditLog.model');
const RazorpayGateway = require('../src/modules/payments/razorpay.service');
const {
  resolveSelectedRole,
  resolveDashboardRole,
} = require('../src/middleware/societyAuth.middleware');
const {
  normalizeMembershipRoles,
  getDashboardPermissions,
  isDashboardCapableRole,
} = require('../src/modules/memberships/membership.roles');
const { toMembershipDTO } = require('../src/modules/societies/society.dto');
const adminService = require('../src/modules/admin/admin.service');
const financeService = require('../src/modules/finance/finance.service');
const {
  validateShopInput,
  validateShopMaintenanceConfigInput,
  validateListQuery,
} = require('../src/modules/finance/finance.validation');
const {
  parseShopCsv,
  normalizeShopImportRows,
} = require('../src/modules/admin/shopImport');
const {
  CONFIRMATION_FLAG,
  EXPECTED_BILL_FLAT_CYCLE_INDEX,
  EXPECTED_BILL_SHOP_CYCLE_INDEX,
  EXPECTED_MEMBERSHIP_SHOP_INDEX,
  runPreflight,
} = require('../scripts/migrateShopModuleIndexes');

const queryChain = (result) => ({
  select() {
    return this;
  },
  lean() {
    return this;
  },
  populate() {
    return this;
  },
  sort() {
    return this;
  },
  skip() {
    return this;
  },
  limit() {
    return this;
  },
  session() {
    return this;
  },
  then(resolve, reject) {
    return Promise.resolve(result).then(resolve, reject);
  },
});

const attachDocSave = (doc) => {
  doc.save = async () => doc;
  return doc;
};

describe('[Unit] Shop Owner & Separate Shop Maintenance Module', () => {
  afterEach(() => {
    mock.restoreAll();
  });

  describe('Models, roles, and index definitions', () => {
    test('Shop and ShopProfile models enforce simplified schema fields, immutability, and uniqueness indexes', async () => {
      const societyId = new mongoose.Types.ObjectId();
      const shop = new Shop({
        society: societyId,
        shopNumber: ' S-01 ',
        shopName: 'Fresh Mart',
      });
      await shop.validate();
      assert.strictEqual(shop.shopNumber, 'S-01');
      assert.strictEqual(shop.shopName, 'Fresh Mart');
      assert.strictEqual(shop.isActive, true);
      assert.strictEqual(Shop.schema.path('society').options.immutable, true);
      assert.deepStrictEqual(
        Object.keys(Shop.schema.paths).sort(),
        ['__v', '_id', 'createdAt', 'isActive', 'shopName', 'shopNumber', 'society', 'updatedAt']
      );
      for (const removedField of ['wing', 'floor', 'areaSqFt', 'category']) {
        assert.strictEqual(Shop.schema.path(removedField), undefined);
      }

      const missingNameShop = new Shop({
        society: societyId,
        shopNumber: 'S-02',
      });
      await assert.rejects(
        () => missingNameShop.validate(),
        (err) => Boolean(err?.errors?.shopName)
      );

      const shopIndexes = Shop.schema.indexes();
      assert.ok(
        shopIndexes.some(
          ([fields, opts]) =>
            fields.society === 1 && fields.shopNumber === 1 && opts.unique === true
        )
      );

      const profile = new ShopProfile({
        society: societyId,
        shops: [shop._id],
        username: 'shop-s01-abc',
        ownerName: 'Ramesh Shah',
        assignedMembershipRole: 'shop_owner',
      });
      await profile.validate();
      assert.strictEqual(profile.username, 'SHOP-S01-ABC');

      const emptyShopsProfile = new ShopProfile({
        society: societyId,
        shops: [],
        username: 'EMPTY-SHOP',
        ownerName: 'Invalid',
      });
      await assert.rejects(
        () => emptyShopsProfile.validate(),
        (err) => Boolean(err?.errors?.shops)
      );

      const profileIndexes = ShopProfile.schema.indexes();
      assert.ok(
        profileIndexes.some(
          ([, opts]) => opts.name === 'one_shop_profile_per_shop' && opts.unique === true
        )
      );
    });

    test('Membership supports flat + multiple shops as resident without dashboard switch, and shop_owner without resident', async () => {
      const userId = new mongoose.Types.ObjectId();
      const societyId = new mongoose.Types.ObjectId();
      const flatId = new mongoose.Types.ObjectId();
      const shop1 = new mongoose.Types.ObjectId();
      const shop2 = new mongoose.Types.ObjectId();

      // Resident owning flat + multiple shops: keeps resident dashboard only (no shop_owner switch)
      const dualMembership = new Membership({
        user: userId,
        society: societyId,
        flat: flatId,
        shops: [shop1, shop2, shop1],
        role: 'resident',
        roles: ['resident', 'shop_owner'],
        status: 'active',
        activatedAt: new Date(),
      });
      await dualMembership.validate();
      assert.deepStrictEqual(
        dualMembership.shops.map(String),
        [String(shop1), String(shop2)]
      );
      const dualDTO = toMembershipDTO(dualMembership);
      assert.strictEqual(dualDTO.flatId, String(flatId));
      assert.deepStrictEqual(dualDTO.shopIds, [String(shop1), String(shop2)]);
      assert.deepStrictEqual(dualDTO.dashboardPermissions, ['resident']);

      // Shop-only owner: shop_owner without forcing resident
      const shopOnlyRoles = normalizeMembershipRoles('shop_owner', ['shop_owner']);
      assert.deepStrictEqual(shopOnlyRoles, ['shop_owner']);
      assert.deepStrictEqual(getDashboardPermissions(shopOnlyRoles), ['shop_owner']);
      assert.strictEqual(isDashboardCapableRole('shop_owner'), true);

      // Shop-only treasurer preserves ['shop_owner', 'treasurer'] without forcing resident
      const shopTreasurerRoles = normalizeMembershipRoles('treasurer', [
        'shop_owner',
        'treasurer',
      ]);
      assert.deepStrictEqual(shopTreasurerRoles, ['shop_owner', 'treasurer']);
      assert.deepStrictEqual(getDashboardPermissions(shopTreasurerRoles), [
        'shop_owner',
        'treasurer',
      ]);

      const membershipIndexes = Membership.schema.indexes();
      assert.ok(
        membershipIndexes.some(
          ([fields, opts]) =>
            fields.society === 1 &&
            fields.shops === 1 &&
            opts.name === 'one_membership_per_shop' &&
            opts.unique === true
        )
      );
    });

    test('Bill, Payment, and Receipt enforce flat XOR shop references and declare partial cycle indexes', async () => {
      const societyId = new mongoose.Types.ObjectId();
      const flatId = new mongoose.Types.ObjectId();
      const shopId = new mongoose.Types.ObjectId();
      const billId = new mongoose.Types.ObjectId();
      const paymentId = new mongoose.Types.ObjectId();
      const payerId = new mongoose.Types.ObjectId();

      const validShopBill = new Bill({
        society: societyId,
        unitType: 'shop',
        shop: shopId,
        billingMonth: 11,
        billingYear: 2026,
        billNumber: 'SBILL-202611-S01',
        chargeBreakdown: { maintenance: 2500 },
        totalAmount: 2500,
        dueDate: new Date('2026-11-10T23:59:59Z'),
        billingCalculationSnapshot: { maintenanceMethod: 'fixed_per_shop' },
      });
      await validShopBill.validate();

      const bothUnitsBill = new Bill({
        society: societyId,
        unitType: 'shop',
        flat: flatId,
        shop: shopId,
        billingMonth: 11,
        billingYear: 2026,
        billNumber: 'SBILL-202611-BAD',
        chargeBreakdown: { maintenance: 2500 },
        totalAmount: 2500,
        dueDate: new Date('2026-11-10T23:59:59Z'),
        billingCalculationSnapshot: { maintenanceMethod: 'fixed_per_shop' },
      });
      await assert.rejects(
        () => bothUnitsBill.validate(),
        (err) => Boolean(err?.errors?.flat)
      );

      const shopPayment = new Payment({
        society: societyId,
        unitType: 'shop',
        shop: shopId,
        bill: billId,
        payer: payerId,
        paymentMethod: 'online',
        amount: 2500,
      });
      await shopPayment.validate();

      const missingUnitReceipt = new Receipt({
        society: societyId,
        unitType: 'shop',
        bill: billId,
        payment: paymentId,
        chargeType: 'maintenance',
        receiptNumber: 'RCT-SBILL-202611-S01-M',
        amountReceived: 2500,
        paymentDate: new Date(),
        issuedAt: new Date(),
      });
      await assert.rejects(
        () => missingUnitReceipt.validate(),
        (err) => Boolean(err?.errors?.shop)
      );

      const billIndexes = Bill.schema.indexes();
      assert.ok(
        billIndexes.some(
          ([, opts]) => opts.name === 'one_bill_per_flat_cycle' && opts.partialFilterExpression?.flat
        )
      );
      assert.ok(
        billIndexes.some(
          ([, opts]) => opts.name === 'one_bill_per_shop_cycle' && opts.partialFilterExpression?.shop
        )
      );

      assert.strictEqual(CONFIRMATION_FLAG, '--confirm-shop-module-index-migration');
      assert.strictEqual(EXPECTED_BILL_FLAT_CYCLE_INDEX.name, 'one_bill_per_flat_cycle');
      assert.strictEqual(EXPECTED_BILL_SHOP_CYCLE_INDEX.name, 'one_bill_per_shop_cycle');
      assert.strictEqual(EXPECTED_MEMBERSHIP_SHOP_INDEX.name, 'one_membership_per_shop');
      assert.strictEqual(typeof runPreflight, 'function');
    });
  });

  describe('Shop configuration, CSV import, and independent billing', () => {
    test('validates separate shop config and shop CSV rows without mixing flat rules', () => {
      const cfg = validateShopMaintenanceConfigInput({
        fixedMonthlyAmount: 3000,
        paymentCycle: 'monthly',
        dueDay: 15,
        interestRate: 18,
        gracePeriodDays: 5,
      });
      assert.deepStrictEqual(cfg, {
        fixedMonthlyAmount: 3000,
        paymentCycle: 'monthly',
        dueDay: 15,
        interestRate: 18,
        gracePeriodDays: 5,
      });

      assert.throws(
        () => validateShopMaintenanceConfigInput({ maintenancePerSqFt: 5 }),
        /not allowed/i
      );

      const shopPayload = validateShopInput({
        shopNumber: 'S-12',
        shopName: 'City Pharmacy',
      });
      assert.deepStrictEqual(shopPayload, {
        shopNumber: 'S-12',
        shopName: 'City Pharmacy',
      });
      assert.throws(
        () => validateShopInput({ shopNumber: 'S-12', shopName: '' }),
        /shopName is required/i
      );
      for (const removedField of ['wing', 'floor', 'areaSqFt', 'category']) {
        assert.throws(
          () =>
            validateShopInput({
              shopNumber: 'S-12',
              shopName: 'City Pharmacy',
              [removedField]: removedField === 'floor' || removedField === 'areaSqFt' ? 1 : 'X',
            }),
          /not allowed/i
        );
      }

      assert.throws(
        () => validateListQuery({ flatId: String(new mongoose.Types.ObjectId()), shopId: String(new mongoose.Types.ObjectId()) }),
        /Cannot filter by both flatId and shopId/i
      );

      assert.throws(
        () => parseShopCsv('shopNumber,ownerName,shopName,wing\nS-01,Asha Patel,Daily Needs,C'),
        /Unknown columns: wing/i
      );
      const parsed = parseShopCsv(
        'shopNumber,shopName,ownerName,existingUsername\nS-01,Daily Needs,Asha Patel,RES-A101'
      );
      const { rows, errors } = normalizeShopImportRows(parsed);
      assert.strictEqual(errors.length, 0);
      assert.strictEqual(rows.length, 1);
      assert.strictEqual(rows[0].shopNumber, 'S-01');
      assert.strictEqual(rows[0].shopName, 'Daily Needs');
      assert.strictEqual(rows[0].existingUsername, 'RES-A101');
    });

    test('generateShopBills bills only active shops with fixed monthly amount, separate dueDay, and interest disabled', async () => {
      const societyId = new mongoose.Types.ObjectId();
      const actorId = new mongoose.Types.ObjectId();
      const shop1 = {
        _id: new mongoose.Types.ObjectId(),
        society: societyId,
        shopNumber: 'S-01',
        shopName: 'Bakery',
        isActive: true,
      };
      const shop2 = {
        _id: new mongoose.Types.ObjectId(),
        society: societyId,
        shopNumber: 'S-02',
        shopName: 'Tailor',
        isActive: true,
      };

      const society = new Society({
        _id: societyId,
        name: 'Lotus Heights',
        address: 'Plot 7',
        city: 'Pune',
        state: 'MH',
        pincode: '411001',
        maintenanceConfig: {
          maintenanceMethod: 'fixed_per_flat',
          fixedMonthlyAmount: 1800,
          dueDay: 10,
        },
        shopMaintenanceConfig: {
          fixedMonthlyAmount: 3500,
          dueDay: 20,
          interestRate: 24,
          gracePeriodDays: 3,
        },
      });

      let existsFilter;
      let shopFindFilter;
      let createdDocs;
      let createOptions;
      let auditOptions;
      let sessionEnded = false;
      mock.method(mongoose, 'startSession', async () => ({
        async withTransaction(fn) {
          return fn();
        },
        async endSession() {
          sessionEnded = true;
        },
      }));
      mock.method(Bill, 'exists', async (filter) => {
        existsFilter = filter;
        return null;
      });
      mock.method(Society, 'findById', async () => society);
      mock.method(Shop, 'find', (filter) => {
        shopFindFilter = filter;
        return queryChain([shop1, shop2]);
      });
      mock.method(Bill, 'create', async (docs, options) => {
        createdDocs = docs;
        createOptions = options;
        return docs.map((d) => ({ ...d, _id: new mongoose.Types.ObjectId(), createdAt: new Date() }));
      });
      mock.method(AuditLog, 'insertMany', async (entries, options) => {
        auditOptions = options;
        return entries;
      });

      const bills = await financeService.generateShopBills({
        societyId,
        actorId,
        billingMonth: 1,
        billingYear: 2025, // past date to prove interest calculation stays disabled
      });

      assert.strictEqual(sessionEnded, true);
      assert.ok(createOptions?.session);
      assert.strictEqual(createOptions?.ordered, true);
      assert.ok(auditOptions?.session);
      assert.strictEqual(auditOptions?.ordered, true);
      assert.strictEqual(existsFilter.unitType, 'shop');
      assert.deepStrictEqual(shopFindFilter, { society: societyId, isActive: true });
      assert.strictEqual(createdDocs.length, 2);
      assert.strictEqual(bills.length, 2);

      for (const bill of bills) {
        assert.strictEqual(bill.unitType, 'shop');
        assert.strictEqual(bill.transactionCategory, 'commercial');
        assert.strictEqual(bill.flatId, null);
        assert.strictEqual(bill.totalAmount, 3500);
        assert.strictEqual(bill.billingCalculationSnapshot.areaSqFt, null);
        assert.strictEqual(bill.chargeBreakdown.maintenance, 3500);
        assert.strictEqual(bill.chargeBreakdown.parking, 0);
        assert.strictEqual(bill.billingCalculationSnapshot.rates.interestEnabled, false);
        assert.strictEqual(bill.billingCalculationSnapshot.rates.dueDay, 20);
        assert.strictEqual(new Date(bill.dueDate).getDate(), 20);
        assert.match(bill.billNumber, /^SBILL-202501-S-0[12]$/);
      }
    });

    test('flat generateBills checks only flat cycle so flat and shop billing cycles never block each other', async () => {
      const societyId = new mongoose.Types.ObjectId();
      const actorId = new mongoose.Types.ObjectId();
      const flatId = new mongoose.Types.ObjectId();

      let flatExistsQuery;
      mock.method(Bill, 'exists', async (filter) => {
        flatExistsQuery = filter;
        return null;
      });
      mock.method(Society, 'findById', async () => ({
        _id: societyId,
        maintenanceConfig: {
          maintenanceMethod: 'fixed_per_flat',
          fixedMonthlyAmount: 2000,
          dueDay: 10,
        },
      }));
      mock.method(Flat, 'find', () =>
        queryChain([{ _id: flatId, society: societyId, wing: 'A', flatNumber: '101' }])
      );
      mock.method(Bill, 'create', async (docs) =>
        docs.map((d) => ({ ...d, _id: new mongoose.Types.ObjectId() }))
      );
      mock.method(AuditLog, 'insertMany', async (entries) => entries);

      const bills = await financeService.generateBills({
        societyId,
        actorId,
        billingMonth: 12,
        billingYear: 2026,
      });

      assert.ok(Array.isArray(flatExistsQuery.$or));
      assert.strictEqual(bills.length, 1);
      assert.strictEqual(bills[0].unitType, 'flat');
      assert.strictEqual(bills[0].transactionCategory, 'residential');
    });
  });

  describe('Multi-unit dashboards, independent Razorpay Pay Now, and access isolation', () => {
    test('dual-unit Resident (1 flat + 2 shops) gets independent per-shop dashboard cards and blocks foreign shops', async () => {
      const societyId = new mongoose.Types.ObjectId();
      const userId = new mongoose.Types.ObjectId();
      const flatId = new mongoose.Types.ObjectId();
      const shopAId = new mongoose.Types.ObjectId();
      const shopBId = new mongoose.Types.ObjectId();
      const foreignShopId = new mongoose.Types.ObjectId();
      const shopABillId = new mongoose.Types.ObjectId();
      const shopBBillId = new mongoose.Types.ObjectId();

      const shopA = {
        _id: shopAId,
        society: societyId,
        shopNumber: 'S-01',
        shopName: 'Studio A',
        isActive: true,
      };
      const shopB = {
        _id: shopBId,
        society: societyId,
        shopNumber: 'S-02',
        shopName: 'Clinic B',
        isActive: true,
      };
      const dueDateFuture = new Date(Date.now() + 5 * 86400000);
      const shopABill = {
        _id: shopABillId,
        society: societyId,
        unitType: 'shop',
        shop: shopA,
        billNumber: 'SBILL-202612-S-01',
        billingMonth: 12,
        billingYear: 2026,
        chargeBreakdown: { maintenance: 3000, water: 0, sinkingFund: 0, repairFund: 0, parking: 0, other: 0 },
        totalAmount: 3000,
        dueDate: dueDateFuture,
        status: 'unpaid',
      };
      const shopBBill = {
        _id: shopBBillId,
        society: societyId,
        unitType: 'shop',
        shop: shopB,
        billNumber: 'SBILL-202612-S-02',
        billingMonth: 12,
        billingYear: 2026,
        chargeBreakdown: { maintenance: 3000, water: 0, sinkingFund: 0, repairFund: 0, parking: 0, other: 0 },
        totalAmount: 3000,
        dueDate: dueDateFuture,
        status: 'paid',
      };

      const dualMembership = {
        role: 'resident',
        userId: String(userId),
        flatId: String(flatId),
        shopIds: [String(shopAId), String(shopBId)],
      };

      mock.method(Bill, 'aggregate', async () => [
        {
          totals: [
            {
              count: 1,
              billedAmount: 2200,
              outstandingAmount: 2200,
              overdueCount: 0,
              overdueAmount: 0,
            },
          ],
          nextDueDate: [{ dueDate: dueDateFuture }],
        },
      ]);
      mock.method(Payment, 'aggregate', async () => []);
      mock.method(Bill, 'find', (query) => {
        if (query.shop) {
          return queryChain([shopABill, shopBBill]);
        }
        return queryChain([]);
      });
      mock.method(Payment, 'find', () => queryChain([]));
      mock.method(Shop, 'find', () => queryChain([shopA, shopB]));
      mock.method(Shop, 'findOne', async () => null);

      const dash = await financeService.dashboard({
        societyId: String(societyId),
        membership: dualMembership,
      });

      assert.strictEqual(dash.role, 'resident');
      assert.strictEqual(dash.flatId, String(flatId));
      // Residential summary stays isolated from shop amounts (2200 only, not 5200!)
      assert.strictEqual(dash.bills.outstandingAmount, 2200);
      assert.strictEqual(dash.shops.length, 2);
      assert.strictEqual(dash.shops[0].shop.shopNumber, 'S-01');
      assert.strictEqual(dash.shops[0].bills.outstandingAmount, 3000);
      assert.strictEqual(dash.shops[0].currentBill.id, String(shopABillId));
      assert.strictEqual(dash.shops[1].shop.shopNumber, 'S-02');
      assert.strictEqual(dash.shops[1].bills.outstandingAmount, 0);
      assert.strictEqual(dash.shops[1].currentBill.status, 'paid');

      // Unauthorized access to another owner's shop / bill / receipt is rejected
      await assert.rejects(
        () =>
          financeService.getShop({
            societyId: String(societyId),
            shopId: String(foreignShopId),
            membership: dualMembership,
          }),
        (err) => err instanceof AppError && err.statusCode === 404
      );

      mock.method(Bill, 'findOne', () =>
        queryChain({
          _id: new mongoose.Types.ObjectId(),
          society: societyId,
          unitType: 'shop',
          shop: foreignShopId,
          chargeBreakdown: { maintenance: 3000 },
          totalAmount: 3000,
        })
      );
      await assert.rejects(
        () =>
          financeService.getBill({
            societyId: String(societyId),
            billId: String(new mongoose.Types.ObjectId()),
            membership: dualMembership,
          }),
        (err) => err instanceof AppError && err.statusCode === 404
      );

      mock.method(Receipt, 'findOne', async () => ({
        _id: new mongoose.Types.ObjectId(),
        society: societyId,
        unitType: 'shop',
        shop: foreignShopId,
      }));
      await assert.rejects(
        () =>
          financeService.getReceipt({
            societyId: String(societyId),
            receiptId: String(new mongoose.Types.ObjectId()),
            membership: dualMembership,
          }),
        (err) => err instanceof AppError && err.statusCode === 404
      );
    });

    test('shop_owner can complete independent Razorpay Pay Now on one shop without affecting flat or other shop bills, issuing separate receipt', async () => {
      const societyId = new mongoose.Types.ObjectId();
      const userId = new mongoose.Types.ObjectId();
      const shop1Id = new mongoose.Types.ObjectId();
      const shop2Id = new mongoose.Types.ObjectId();
      const shop1BillId = new mongoose.Types.ObjectId();
      const paymentId = new mongoose.Types.ObjectId();
      const membership = {
        role: 'shop_owner',
        userId: String(userId),
        flatId: null,
        shopIds: [String(shop1Id), String(shop2Id)],
      };

      const shop1Bill = attachDocSave({
        _id: shop1BillId,
        society: societyId,
        unitType: 'shop',
        shop: shop1Id,
        flat: null,
        billNumber: 'SBILL-202612-S01',
        chargeBreakdown: { maintenance: 4000, parking: 0 },
        totalAmount: 4000,
        status: 'unpaid',
      });

      let createdPayment;
      let createdReceipts;
      mock.method(Bill, 'findOne', (filter) => {
        if (filter && filter._id) {
          assert.strictEqual(String(filter._id), String(shop1BillId));
        }
        return queryChain(shop1Bill);
      });
      mock.method(Payment, 'exists', async () => false);
      mock.method(Payment, 'findOne', (filter) => {
        if (filter?._id && String(filter._id) === String(paymentId)) {
          return queryChain(createdPayment);
        }
        if (filter?.gatewayOrderId === 'order_shop_1') {
          return queryChain(createdPayment);
        }
        if (filter?.gatewayPaymentId) {
          return queryChain(null);
        }
        return queryChain(null);
      });
      mock.method(Payment, 'create', async (input) => {
        assert.strictEqual(input.unitType, 'shop');
        assert.strictEqual(String(input.shop), String(shop1Id));
        assert.strictEqual(input.flat, undefined);
        createdPayment = attachDocSave({
          ...input,
          _id: paymentId,
          $locals: {},
        });
        return createdPayment;
      });
      mock.method(RazorpayGateway, 'createOrder', async ({ amount }) => {
        assert.strictEqual(amount, 400000);
        return {
          id: 'order_shop_1',
          amount: 400000,
          currency: 'INR',
          status: 'created',
        };
      });

      const order = await financeService.createRazorpayOrder({
        societyId: String(societyId),
        billId: String(shop1BillId),
        userId: String(userId),
        membership,
      });
      assert.strictEqual(order.orderId, 'order_shop_1');
      assert.strictEqual(order.amount, 400000);

      // Now verify Razorpay checkout completion
      mock.method(RazorpayGateway, 'verifyCheckoutSignature', () => true);
      mock.method(RazorpayGateway, 'fetchOrder', async () => ({
        id: 'order_shop_1',
        amount: 400000,
        currency: 'INR',
        status: 'paid',
      }));
      mock.method(RazorpayGateway, 'fetchPayment', async () => ({
        id: 'pay_shop_1',
        order_id: 'order_shop_1',
        amount: 400000,
        currency: 'INR',
        status: 'captured',
      }));
      mock.method(mongoose, 'startSession', async () => ({
        async withTransaction(fn) {
          await fn();
        },
        async endSession() {},
      }));
      mock.method(Receipt, 'create', async (docs) => {
        createdReceipts = docs.map((d) => ({
          ...d,
          _id: new mongoose.Types.ObjectId(),
        }));
        return createdReceipts;
      });
      mock.method(AuditLog, 'create', async (docs) => docs);

      const completion = await financeService.verifyRazorpayPayment({
        societyId: String(societyId),
        userId: String(userId),
        membership,
        orderId: 'order_shop_1',
        paymentId: 'pay_shop_1',
        signature: 'valid_sig',
      });

      assert.strictEqual(completion.payment.status, 'completed');
      assert.strictEqual(completion.payment.unitType, 'shop');
      assert.strictEqual(completion.payment.transactionCategory, 'commercial');
      assert.strictEqual(completion.payment.shopId, String(shop1Id));
      assert.strictEqual(completion.payment.flatId, null);
      assert.strictEqual(shop1Bill.status, 'paid');
      assert.strictEqual(completion.receipts.length, 1);
      assert.strictEqual(completion.receipts[0].unitType, 'shop');
      assert.strictEqual(completion.receipts[0].transactionCategory, 'commercial');
      assert.strictEqual(completion.receipts[0].shopId, String(shop1Id));
      assert.strictEqual(completion.receipts[0].flatId, null);
      assert.strictEqual(completion.receipts[0].receiptNumber, 'RCT-SBILL-202612-S01-M');

      // Ensure shop_owner cannot view residential flats
      const flats = await financeService.listFlats({
        societyId: String(societyId),
        membership,
      });
      assert.deepStrictEqual(flats, []);
    });

    test('Treasurer and Secretary dashboards report residential, shop, and combined collection totals separately', async () => {
      const societyId = new mongoose.Types.ObjectId();

      mock.method(Bill, 'aggregate', async () => [
        {
          totals: [
            {
              count: 15,
              billedAmount: 45000,
              outstandingAmount: 15000,
              overdueCount: 2,
              overdueAmount: 5000,
            },
          ],
          residentialTotals: [
            {
              count: 10,
              billedAmount: 30000,
              outstandingAmount: 9000,
              overdueCount: 1,
              overdueAmount: 2000,
            },
          ],
          shopTotals: [
            {
              count: 5,
              billedAmount: 15000,
              outstandingAmount: 6000,
              overdueCount: 1,
              overdueAmount: 3000,
            },
          ],
          flatCompliance: [
            {
              billedFlats: 10,
              fullyPaidFlats: 7,
              flatsWithOutstanding: 3,
              overdueFlats: 1,
            },
          ],
          shopCompliance: [
            {
              billedShops: 5,
              fullyPaidShops: 3,
              shopsWithOutstanding: 2,
              overdueShops: 1,
            },
          ],
        },
      ]);
      mock.method(Payment, 'aggregate', async () => [
        { _id: { status: 'completed', unitType: 'flat' }, count: 7, amount: 21000 },
        { _id: { status: 'completed', unitType: 'shop' }, count: 3, amount: 9000 },
        { _id: { status: 'pending_verification', unitType: 'shop' }, count: 1, amount: 3000 },
      ]);
      mock.method(Flat, 'countDocuments', async () => 10);
      mock.method(Shop, 'countDocuments', async (filter) =>
        filter.isActive === true ? 4 : 5
      );
      mock.method(Bill, 'find', () => queryChain([]));
      mock.method(Payment, 'find', () => queryChain([]));

      for (const role of ['treasurer', 'secretary']) {
        const dash = await financeService.dashboard({
          societyId: String(societyId),
          membership: { role },
        });
        assert.deepStrictEqual(dash.shops, { total: 5, active: 4 });
        assert.strictEqual(dash.collections.completedAmount, 30000);
        assert.strictEqual(dash.residentialSummary.collections.completedAmount, 21000);
        assert.strictEqual(dash.residentialSummary.bills.outstandingAmount, 9000);
        assert.strictEqual(dash.shopSummary.collections.completedAmount, 9000);
        assert.strictEqual(dash.shopSummary.bills.outstandingAmount, 6000);
        assert.deepStrictEqual(dash.shopSummary.pendingPaymentVerifications, {
          count: 1,
          amount: 3000,
        });
        assert.deepStrictEqual(dash.shopCompliance, {
          billedShops: 5,
          fullyPaidShops: 3,
          shopsWithOutstanding: 2,
          overdueShops: 1,
        });
        assert.strictEqual(dash.combinedSummary.collections.completedAmount, 30000);
      }
    });

    test('offline payment verification on a shop bill issues a commercial receipt without affecting flat bills', async () => {
      const societyId = new mongoose.Types.ObjectId();
      const shopOwnerId = new mongoose.Types.ObjectId();
      const treasurerId = new mongoose.Types.ObjectId();
      const shopId = new mongoose.Types.ObjectId();
      const shopBillId = new mongoose.Types.ObjectId();
      const paymentId = new mongoose.Types.ObjectId();

      const shopBill = attachDocSave({
        _id: shopBillId,
        society: societyId,
        unitType: 'shop',
        shop: shopId,
        billNumber: 'SBILL-202612-S03',
        chargeBreakdown: { maintenance: 2800, parking: 0 },
        totalAmount: 2800,
        dueDate: new Date(Date.now() + 86400000),
        status: 'unpaid',
      });

      let storedPayment;
      mock.method(Bill, 'findOne', () => queryChain(shopBill));
      mock.method(Payment, 'exists', async () => false);
      mock.method(Payment, 'create', async (input) => {
        assert.strictEqual(input.unitType, 'shop');
        assert.strictEqual(String(input.shop), String(shopId));
        assert.strictEqual(input.flat, undefined);
        storedPayment = attachDocSave({
          ...input,
          _id: paymentId,
          verification: {},
          $locals: {},
        });
        return storedPayment;
      });
      mock.method(AuditLog, 'create', async (entries) => entries);

      const submitted = await financeService.submitOfflinePayment({
        societyId: String(societyId),
        billId: String(shopBillId),
        userId: String(shopOwnerId),
        membership: {
          role: 'shop_owner',
          userId: String(shopOwnerId),
          flatId: null,
          shopIds: [String(shopId)],
        },
        offlineMode: 'upi',
        transactionReference: 'UTR-SHOP-9911',
      });
      assert.strictEqual(submitted.status, 'pending_verification');
      assert.strictEqual(submitted.unitType, 'shop');
      assert.strictEqual(submitted.transactionCategory, 'commercial');

      mock.method(mongoose, 'startSession', async () => ({
        async withTransaction(fn) {
          await fn();
        },
        async endSession() {},
      }));
      mock.method(Payment, 'findOne', () => queryChain(storedPayment));
      mock.method(Receipt, 'create', async (docs) =>
        docs.map((d) => ({ ...d, _id: new mongoose.Types.ObjectId() }))
      );

      const verified = await financeService.verifyOfflinePayment({
        societyId: String(societyId),
        paymentId: String(paymentId),
        actorId: String(treasurerId),
        decision: 'approve',
      });

      assert.strictEqual(verified.payment.status, 'completed');
      assert.strictEqual(verified.payment.transactionCategory, 'commercial');
      assert.strictEqual(shopBill.status, 'paid');
      assert.strictEqual(verified.receipts.length, 1);
      assert.strictEqual(verified.receipts[0].unitType, 'shop');
      assert.strictEqual(verified.receipts[0].shopId, String(shopId));
      assert.strictEqual(verified.receipts[0].receiptNumber, 'RCT-SBILL-202612-S03-M');
    });

    test('generateShopBills rolls back all writes inside transaction when a later bill or audit write fails', async () => {
      const societyId = new mongoose.Types.ObjectId();
      const actorId = new mongoose.Types.ObjectId();
      const shop1 = {
        _id: new mongoose.Types.ObjectId(),
        society: societyId,
        shopNumber: 'S-10',
        isActive: true,
      };
      const shop2 = {
        _id: new mongoose.Types.ObjectId(),
        society: societyId,
        shopNumber: 'S-11',
        isActive: true,
      };
      const society = new Society({
        _id: societyId,
        name: 'Emerald Arcade',
        address: 'Road 4',
        city: 'Pune',
        state: 'MH',
        pincode: '411002',
        shopMaintenanceConfig: { fixedMonthlyAmount: 4200, dueDay: 15 },
      });

      const committedBills = [];
      const committedAudits = [];
      let txBills = null;
      let txAudits = null;
      let failOnSecondBill = true;

      mock.method(mongoose, 'startSession', async () => ({
        async withTransaction(fn) {
          txBills = [];
          txAudits = [];
          try {
            const out = await fn();
            committedBills.push(...txBills);
            committedAudits.push(...txAudits);
            return out;
          } catch (error) {
            txBills = null;
            txAudits = null;
            throw error;
          }
        },
        async endSession() {},
      }));
      mock.method(Bill, 'exists', async () =>
        committedBills.length > 0 ? { _id: committedBills[0]._id } : null
      );
      mock.method(Society, 'findById', async () => society);
      mock.method(Shop, 'find', () => queryChain([shop1, shop2]));
      mock.method(Bill, 'create', async (docs, options) => {
        assert.ok(options?.session);
        assert.strictEqual(options?.ordered, true);
        const saved = [];
        for (let i = 0; i < docs.length; i += 1) {
          if (failOnSecondBill && i === 1) {
            throw new Error('Simulated mid-batch write failure on second shop bill');
          }
          const created = { ...docs[i], _id: new mongoose.Types.ObjectId(), createdAt: new Date() };
          txBills.push(created);
          saved.push(created);
        }
        return saved;
      });
      mock.method(AuditLog, 'insertMany', async (entries, options) => {
        assert.ok(options?.session);
        assert.strictEqual(options?.ordered, true);
        txAudits.push(...entries);
        return entries;
      });

      await assert.rejects(
        () =>
          financeService.generateShopBills({
            societyId,
            actorId,
            billingMonth: 2,
            billingYear: 2026,
          }),
        /Simulated mid-batch write failure/
      );
      assert.strictEqual(committedBills.length, 0);
      assert.strictEqual(committedAudits.length, 0);

      // Retrying once transient write failure is gone succeeds for the entire cycle cleanly.
      failOnSecondBill = false;
      const retried = await financeService.generateShopBills({
        societyId,
        actorId,
        billingMonth: 2,
        billingYear: 2026,
      });
      assert.strictEqual(retried.length, 2);
      assert.strictEqual(committedBills.length, 2);
      assert.strictEqual(committedAudits.length, 2);

      // Re-running the committed cycle still raises 409 duplicate cycle protection.
      await assert.rejects(
        () =>
          financeService.generateShopBills({
            societyId,
            actorId,
            billingMonth: 2,
            billingYear: 2026,
          }),
        (err) => err instanceof AppError && err.statusCode === 409
      );
    });

    test('shop collection totals exclude completed payments missing a valid paid shop bill and pipeline enforces unitType match', async () => {
      const societyId = new mongoose.Types.ObjectId();
      const otherSocietyId = new mongoose.Types.ObjectId();
      const shopOwnerId = new mongoose.Types.ObjectId();
      const shopAId = new mongoose.Types.ObjectId();
      const shopBId = new mongoose.Types.ObjectId();

      const validPaidShopBillId = new mongoose.Types.ObjectId();
      const unpaidShopBillId = new mongoose.Types.ObjectId();
      const otherShopPaidBillId = new mongoose.Types.ObjectId();
      const wrongSocietyBillId = new mongoose.Types.ObjectId();
      const corruptedFlatTypedBillId = new mongoose.Types.ObjectId();
      const flatBillId = new mongoose.Types.ObjectId();

      const shopA = {
        _id: shopAId,
        society: societyId,
        shopNumber: 'S-201',
        shopName: 'Chemist',
        isActive: true,
      };
      const shopB = {
        _id: shopBId,
        society: societyId,
        shopNumber: 'S-202',
        shopName: 'Grocery',
        isActive: true,
      };

      const validPaidShopBill = {
        _id: validPaidShopBillId,
        society: societyId,
        unitType: 'shop',
        shop: shopAId,
        billNumber: 'SBILL-202612-S201',
        chargeBreakdown: { maintenance: 3500, parking: 0 },
        totalAmount: 3500,
        dueDate: new Date('2026-12-20'),
        status: 'paid',
      };
      const unpaidShopBill = {
        _id: unpaidShopBillId,
        society: societyId,
        unitType: 'shop',
        shop: shopAId,
        billNumber: 'SBILL-202612-S201-UNPAID',
        chargeBreakdown: { maintenance: 3500, parking: 0 },
        totalAmount: 3500,
        dueDate: new Date('2027-01-20'),
        status: 'unpaid',
      };
      const otherShopBill = {
        _id: otherShopPaidBillId,
        society: societyId,
        unitType: 'shop',
        shop: shopBId,
        billNumber: 'SBILL-202612-S202',
        chargeBreakdown: { maintenance: 3500, parking: 0 },
        totalAmount: 3500,
        dueDate: new Date('2026-12-20'),
        status: 'paid',
      };
      const wrongSocietyBill = {
        _id: wrongSocietyBillId,
        society: otherSocietyId,
        unitType: 'shop',
        shop: shopAId,
        billNumber: 'SBILL-OTHER-SOC',
        chargeBreakdown: { maintenance: 900, parking: 0 },
        totalAmount: 900,
        dueDate: new Date('2026-12-20'),
        status: 'paid',
      };
      const corruptedFlatTypedBill = {
        _id: corruptedFlatTypedBillId,
        society: societyId,
        unitType: 'flat',
        shop: shopAId,
        billNumber: 'CORRUPT-FLAT-TYPE',
        chargeBreakdown: { maintenance: 800, parking: 0 },
        totalAmount: 800,
        dueDate: new Date('2026-12-20'),
        status: 'paid',
      };

      const payments = [
        // 1. Valid completed payment linked to paid shopA bill -> COUNTED (3500)
        {
          _id: new mongoose.Types.ObjectId(),
          society: societyId,
          unitType: 'shop',
          shop: shopAId,
          bill: validPaidShopBillId,
          payer: shopOwnerId,
          paymentMethod: 'online',
          amount: 3500,
          status: 'completed',
        },
        // 2. Orphan completed payment with null bill -> EXCLUDED
        {
          _id: new mongoose.Types.ObjectId(),
          society: societyId,
          unitType: 'shop',
          shop: shopAId,
          bill: null,
          payer: shopOwnerId,
          paymentMethod: 'online',
          amount: 9999,
          status: 'completed',
        },
        // 3. Completed payment pointing to a deleted / non-existent bill -> EXCLUDED
        {
          _id: new mongoose.Types.ObjectId(),
          society: societyId,
          unitType: 'shop',
          shop: shopAId,
          bill: new mongoose.Types.ObjectId(),
          payer: shopOwnerId,
          paymentMethod: 'online',
          amount: 4500,
          status: 'completed',
        },
        // 4. Completed payment pointing to a flat bill -> EXCLUDED
        {
          _id: new mongoose.Types.ObjectId(),
          society: societyId,
          unitType: 'shop',
          shop: shopAId,
          bill: flatBillId,
          payer: shopOwnerId,
          paymentMethod: 'online',
          amount: 2200,
          status: 'completed',
        },
        // 5. Completed payment pointing to another shop's bill -> EXCLUDED
        {
          _id: new mongoose.Types.ObjectId(),
          society: societyId,
          unitType: 'shop',
          shop: shopAId,
          bill: otherShopPaidBillId,
          payer: shopOwnerId,
          paymentMethod: 'online',
          amount: 3500,
          status: 'completed',
        },
        // 6. Completed payment linked to an unpaid shop bill -> EXCLUDED
        {
          _id: new mongoose.Types.ObjectId(),
          society: societyId,
          unitType: 'shop',
          shop: shopAId,
          bill: unpaidShopBillId,
          payer: shopOwnerId,
          paymentMethod: 'online',
          amount: 3500,
          status: 'completed',
        },
        // 7. Completed payment linked to a foreign society's bill or flat-typed bill -> EXCLUDED
        {
          _id: new mongoose.Types.ObjectId(),
          society: societyId,
          unitType: 'shop',
          shop: shopAId,
          bill: wrongSocietyBillId,
          payer: shopOwnerId,
          paymentMethod: 'online',
          amount: 900,
          status: 'completed',
        },
        {
          _id: new mongoose.Types.ObjectId(),
          society: societyId,
          unitType: 'shop',
          shop: shopAId,
          bill: corruptedFlatTypedBillId,
          payer: shopOwnerId,
          paymentMethod: 'online',
          amount: 800,
          status: 'completed',
        },
        // 8. Valid pending offline payment for unpaid shop bill -> counted in pending only
        {
          _id: new mongoose.Types.ObjectId(),
          society: societyId,
          unitType: 'shop',
          shop: shopAId,
          bill: unpaidShopBillId,
          payer: shopOwnerId,
          paymentMethod: 'offline',
          amount: 3500,
          status: 'pending_verification',
        },
      ];

      mock.method(Shop, 'find', () => queryChain([shopA, shopB]));
      mock.method(Bill, 'find', () =>
        queryChain([
          validPaidShopBill,
          unpaidShopBill,
          otherShopBill,
          wrongSocietyBill,
          corruptedFlatTypedBill,
        ])
      );
      mock.method(Payment, 'find', () => queryChain(payments));

      const dash = await financeService.dashboard({
        societyId: String(societyId),
        membership: {
          role: 'shop_owner',
          userId: String(shopOwnerId),
          flatId: null,
          shopIds: [String(shopAId), String(shopBId)],
        },
      });

      assert.strictEqual(dash.collections.completedAmount, 3500);
      assert.strictEqual(dash.shops[0].collections.completedAmount, 3500);
      assert.strictEqual(dash.shops[1].collections.completedAmount, 0);
      assert.deepStrictEqual(dash.pendingPaymentVerifications, { count: 1, amount: 3500 });

      // Verify officer dashboardPaymentPipeline strictly matches linkedBill.unitType & unit IDs.
      const pipeline = financeService.dashboardPaymentPipeline({
        societyId,
        flatId: null,
        payerId: null,
      });
      const lookupStage = pipeline.find((stage) => stage.$lookup)?.$lookup;
      assert.ok(lookupStage);
      assert.ok(lookupStage.let.paymentUnitType);
      const exprAnd = lookupStage.pipeline[0].$match.$expr.$and;
      const exprText = JSON.stringify(exprAnd);
      assert.ok(exprText.includes('$$paymentUnitType'));
      assert.ok(exprText.includes('$$paymentShop'));
      assert.ok(exprText.includes('$$paymentFlat'));
      assert.ok(pipeline.some((stage) => stage.$unwind === '$linkedBill'));
      assert.ok(
        pipeline.some(
          (stage) => stage.$group?._id?.unitType && stage.$group?.amount?.$sum === '$amount'
        )
      );
    });

    test('Membership model enforces same-society shop ownership and rejects invalid role-unit combinations', async () => {
      const userId = new mongoose.Types.ObjectId();
      const societyA = new mongoose.Types.ObjectId();
      const societyB = new mongoose.Types.ObjectId();
      const flatA = new mongoose.Types.ObjectId();
      const shopInA = new mongoose.Types.ObjectId();
      const shopInB = new mongoose.Types.ObjectId();

      mock.method(Shop, 'find', (filter = {}) => {
        const ids = (filter._id?.$in || []).map(String);
        const rows = [];
        if (String(filter.society) === String(societyA) && ids.includes(String(shopInA))) {
          rows.push({ _id: shopInA, society: societyA });
        }
        if (String(filter.society) === String(societyB) && ids.includes(String(shopInB))) {
          rows.push({ _id: shopInB, society: societyB });
        }
        return queryChain(rows);
      });

      const crossSocietyMembership = new Membership({
        user: userId,
        society: societyA,
        flat: null,
        shops: [shopInA, shopInB],
        role: 'shop_owner',
        roles: ['shop_owner'],
        status: 'active',
        activatedAt: new Date(),
      });
      await assert.rejects(
        () => crossSocietyMembership.validate(),
        (err) => Boolean(err?.errors?.shops)
      );

      // Query updates touching shops also reject foreign shops.
      await assert.rejects(
        () =>
          Membership.findOneAndUpdate(
            { user: userId, society: societyA },
            { $set: { shops: [shopInB] } },
            { authorizedOperation: true }
          ),
        /must exist and belong to the membership society/
      );

      // Invalid role combinations:
      const shopOnlyWithFlat = new Membership({
        user: userId,
        society: societyA,
        flat: flatA,
        shops: [shopInA],
        role: 'shop_owner',
        roles: ['shop_owner'],
        status: 'active',
        activatedAt: new Date(),
      });
      await assert.rejects(
        () => shopOnlyWithFlat.validate(),
        (err) => Boolean(err?.errors?.flat)
      );

      const shopTreasurerWithFlatNoResident = new Membership({
        user: userId,
        society: societyA,
        flat: flatA,
        shops: [shopInA],
        role: 'treasurer',
        roles: ['shop_owner', 'treasurer'],
        status: 'active',
        activatedAt: new Date(),
      });
      await assert.rejects(
        () => shopTreasurerWithFlatNoResident.validate(),
        (err) => Boolean(err?.errors?.flat)
      );

      const shopOwnerWithoutShops = new Membership({
        user: userId,
        society: societyA,
        flat: null,
        shops: [],
        role: 'shop_owner',
        roles: ['shop_owner'],
        status: 'active',
        activatedAt: new Date(),
      });
      await assert.rejects(
        () => shopOwnerWithoutShops.validate(),
        (err) => Boolean(err?.errors?.shops)
      );

      const residentWithShopNoFlat = new Membership({
        user: userId,
        society: societyA,
        flat: null,
        shops: [shopInA],
        role: 'resident',
        roles: ['resident', 'shop_owner'],
        status: 'active',
        activatedAt: new Date(),
      });
      await assert.rejects(
        () => residentWithShopNoFlat.validate(),
        (err) => Boolean(err?.errors?.flat)
      );

      // Committee members (treasurer with flat + admin with/without flat) retain their roles without becoming shop_owner
      const treasurerWithShop = new Membership({
        user: userId,
        society: societyA,
        flat: flatA,
        shops: [shopInA],
        role: 'treasurer',
        roles: ['treasurer'],
        status: 'active',
        activatedAt: new Date(),
      });
      await treasurerWithShop.validate();
      assert.deepStrictEqual(treasurerWithShop.roles, ['resident', 'treasurer']);

      const adminWithShop = new Membership({
        user: userId,
        society: societyA,
        flat: null,
        shops: [shopInA],
        role: 'admin',
        roles: ['admin'],
        status: 'active',
        activatedAt: new Date(),
      });
      await adminWithShop.validate();
      assert.deepStrictEqual(adminWithShop.roles, ['admin']);

      // Suspended membership cannot attach new units
      const suspendedMembership = new Membership({
        user: userId,
        society: societyA,
        flat: flatA,
        shops: [],
        role: 'resident',
        status: 'suspended',
      });
      suspendedMembership.isNew = false;
      suspendedMembership.shops = [shopInA];
      await assert.rejects(
        () => suspendedMembership.validate(),
        (err) => Boolean(err?.errors?.status)
      );
    });

    test('importShopsCsv keeps unrelated owners separate even with shared contactEmail and supports explicit ownerGroup', async () => {
      const societyId = new mongoose.Types.ObjectId();
      const actorId = new mongoose.Types.ObjectId();
      const society = {
        _id: societyId,
        code: 'LHK',
        wings: ['A', 'B'],
        isActive: true,
      };

      const createdProfiles = [];
      mock.method(mongoose, 'startSession', async () => ({
        async withTransaction(fn) {
          return fn();
        },
        async endSession() {},
      }));
      mock.method(Society, 'findById', async () => society);
      mock.method(Shop, 'find', () => queryChain([]));
      mock.method(ResidentProfile, 'find', () => queryChain([]));
      mock.method(Membership, 'find', () => queryChain([]));
      mock.method(ResidentProfile, 'exists', async () => false);
      mock.method(ShopProfile, 'exists', async () => false);
      mock.method(User, 'exists', async () => false);
      mock.method(Shop, 'insertMany', async (docs) =>
        docs.map((doc) => ({ ...doc, _id: new mongoose.Types.ObjectId() }))
      );
      mock.method(ShopProfile, 'create', async (docs) => {
        const saved = docs.map((doc) => ({
          ...doc,
          _id: new mongoose.Types.ObjectId(),
          status: 'eligible',
        }));
        createdProfiles.push(...saved);
        return saved;
      });
      mock.method(AuditLog, 'insertMany', async (entries) => entries);

      // Two distinct shops sharing contactEmail must produce two separate ShopProfiles.
      const sharedEmailCsv = [
        'shopNumber,shopName,ownerName,contactEmail',
        'S-101,Ananya Traders,Ananya Stores,accounts@sharedbroker.example',
        'S-102,Vikram Hardware Store,Vikram Hardware,accounts@sharedbroker.example',
      ].join('\n');

      const imported = await adminService.importShopsCsv({
        societyId: String(societyId),
        actorId: String(actorId),
        csvText: sharedEmailCsv,
      });

      assert.strictEqual(imported.imported, true);
      assert.strictEqual(imported.profiles.length, 2);
      assert.strictEqual(createdProfiles.length, 2);
      assert.strictEqual(imported.profiles[0].shopIds.length, 1);
      assert.strictEqual(imported.profiles[1].shopIds.length, 1);
      assert.notStrictEqual(
        imported.profiles[0].shopIds[0],
        imported.profiles[1].shopIds[0]
      );

      // Conflicting ownerName within explicit ownerGroup is rejected during preview.
      const conflictingGroupCsv = [
        'shopNumber,shopName,ownerName,ownerGroup,contactEmail',
        'S-201,Jewels One,Meera Jewels,GRP-1,meera@example.com',
        'S-202,Other Store,Other Owner,GRP-1,meera@example.com',
      ].join('\n');
      const invalidPreview = await adminService.previewShopsCsv({
        societyId: String(societyId),
        csvText: conflictingGroupCsv,
      });
      assert.strictEqual(invalidPreview.valid, false);
      assert.ok(invalidPreview.errors.some((e) => e.field === 'ownerGroup'));

      // Consistent explicit ownerGroup combines multiple shops under one ShopProfile.
      createdProfiles.length = 0;
      const validGroupCsv = [
        'shopNumber,shopName,ownerName,ownerGroup,contactEmail',
        'S-301,Jewels North,Meera Jewels,GRP-2,meera@example.com',
        'S-302,Jewels South,Meera Jewels,GRP-2,meera@example.com',
      ].join('\n');
      const groupedImport = await adminService.importShopsCsv({
        societyId: String(societyId),
        actorId: String(actorId),
        csvText: validGroupCsv,
      });
      assert.strictEqual(groupedImport.imported, true);
      assert.strictEqual(groupedImport.profiles.length, 1);
      assert.strictEqual(groupedImport.profiles[0].shopIds.length, 2);
    });

    test('resolveDashboardRole and resolveSelectedRole enforce resident-only switch for multi-unit owners and shop-only permissions otherwise', () => {
      const dualReq = {
        query: { role: 'shop_owner' },
        membership: {
          status: 'active',
          role: 'resident',
          roles: ['resident', 'shop_owner'],
          flatId: String(new mongoose.Types.ObjectId()),
          shopIds: [
            String(new mongoose.Types.ObjectId()),
            String(new mongoose.Types.ObjectId()),
          ],
        },
      };

      let selectedErr;
      resolveSelectedRole(dualReq, {}, (err) => {
        selectedErr = err;
      });
      assert.strictEqual(selectedErr?.statusCode, 403);

      let dashErr;
      resolveDashboardRole(dualReq, {}, (err) => {
        dashErr = err;
      });
      assert.strictEqual(dashErr?.statusCode, 403);

      const residentReq = {
        ...dualReq,
        query: { role: 'resident' },
      };
      let residentErr;
      resolveDashboardRole(residentReq, {}, (err) => {
        residentErr = err;
      });
      assert.strictEqual(residentErr, undefined);
      assert.strictEqual(residentReq.effectiveMembership.role, 'resident');
      assert.strictEqual(residentReq.effectiveMembership.shopIds.length, 2);
    });
  });
});
