#!/usr/bin/env node
'use strict';

const crypto = require('node:crypto');
const path = require('node:path');
const dotenv = require('dotenv');
const mongoose = require('mongoose');

const backendDir = path.resolve(__dirname, '..');

const connectDB = require('../src/config/database');
const Society = require('../src/modules/societies/society.model');
const Flat = require('../src/modules/flats/flat.model');
const Shop = require('../src/modules/shops/shop.model');
const User = require('../src/modules/users/user.model');
const Membership = require('../src/modules/memberships/membership.model');
const ResidentProfile = require('../src/modules/residentProfiles/residentProfile.model');
const ShopProfile = require('../src/modules/shops/shopProfile.model');
const Bill = require('../src/modules/bills/bill.model');
const Payment = require('../src/modules/payments/payment.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const AuditLog = require('../src/modules/audit/auditLog.model');
const { sameIndexDefinition } = require('./indexAuditUtils');
const { hashPassword, verifyPassword } = require('../src/utils/password');
const { validateLoginInput } = require('../src/modules/auth/auth.validation');
const { validateRegisterInput } = require('../src/modules/auth/auth.validation');
const { normalizeMembershipRoles } = require('../src/modules/memberships/membership.roles');
const { calculateBillCharges } = require('../src/modules/finance/finance.service');
const { toMaintenanceConfigDTO } = require('../src/modules/finance/finance.dto');
const {
  generateActivationCode,
  hashActivationCode,
  activationCodesMatch,
} = require('../src/modules/societies/activationCode.utils');

const APPROVED_TARGET_DB_NAME = 'test1';
const FORBIDDEN_DB_NAMES = Object.freeze(['test', 'production']);
const SEED_MODELS = Object.freeze([
  Society,
  User,
  Flat,
  Shop,
  Membership,
  ResidentProfile,
  ShopProfile,
  Bill,
  Payment,
  Receipt,
  AuditLog,
]);
const PRESERVED_CALLER_ENV_KEYS = Object.freeze([
  'NODE_ENV',
  'MONGODB_URI',
  'MONGODB_DB_NAME',
  'MONGODB_TARGET_ENV',
  'MONGODB_AUTO_INDEX',
  'RESIDENT_ONBOARDING_ENABLED',
]);
const SOCIETY_CODE = 'SEDMO';
const SOCIETY_NAME = 'Society Ease Demo';
const BILLING_MONTH = 11;
const BILLING_YEAR = 2026;
const DEMO_PASSWORD = 'Demo@SocEase2026!';
const SOCIETY_ACTOR_EMAIL = 'admin@societyease-demo.test';
const VALIDATION_ONLY_ACTIVATION_CODE = 'SE-AAAA-BBBB';

const flatSpecs = [
  { wing: 'A', flatNumber: '101', floor: 1, areaSqFt: 560, flatType: '1BHK', parkingNumber: null, residentName: 'Aarav Mehta', role: 'secretary' },
  { wing: 'A', flatNumber: '102', floor: 1, areaSqFt: 610, flatType: '1BHK', parkingNumber: 'A-P01', residentName: 'Ananya Shah', role: 'treasurer' },
  { wing: 'A', flatNumber: '103', floor: 1, areaSqFt: 890, flatType: '2BHK', parkingNumber: null, residentName: 'Rohan Desai', role: 'resident' },
  { wing: 'A', flatNumber: '104', floor: 1, areaSqFt: 940, flatType: '2BHK', parkingNumber: 'A-P02', residentName: 'Diya Kapoor', role: 'resident' },
  { wing: 'A', flatNumber: '201', floor: 2, areaSqFt: 575, flatType: '1BHK', parkingNumber: null, residentName: 'Kabir Nair', role: 'resident' },
  { wing: 'A', flatNumber: '202', floor: 2, areaSqFt: 625, flatType: '1BHK', parkingNumber: 'A-P03', residentName: 'Isha Kulkarni', role: 'resident' },
  { wing: 'A', flatNumber: '203', floor: 2, areaSqFt: 910, flatType: '2BHK', parkingNumber: 'A-P04', residentName: 'Vihaan Rao', role: 'resident' },
  { wing: 'A', flatNumber: '204', floor: 2, areaSqFt: 980, flatType: '2BHK', parkingNumber: null, residentName: 'Mira Joshi', role: 'resident' },
  { wing: 'A', flatNumber: '301', floor: 3, areaSqFt: 555, flatType: '1BHK', parkingNumber: 'A-P05', residentName: 'Arjun Iyer', role: 'resident' },
  { wing: 'A', flatNumber: '302', floor: 3, areaSqFt: 920, flatType: '2BHK', parkingNumber: null, residentName: 'Sana Khan', role: 'resident' },
  { wing: 'A', flatNumber: '303', floor: 3, areaSqFt: 1040, flatType: '2BHK', parkingNumber: 'A-P06', residentName: 'Reyansh Patil', role: 'resident' },
  { wing: 'A', flatNumber: '304', floor: 3, areaSqFt: 995, flatType: '2BHK', parkingNumber: null, residentName: 'Tara Menon', role: 'resident' },
];

const accountSpecs = [
  {
    key: 'admin', fullName: 'Society Demo Administrator', username: 'SEDMO-ADMIN',
    email: SOCIETY_ACTOR_EMAIL, phone: '+91 90000 05000', role: 'admin', flatNumber: null,
  },
  ...flatSpecs.map((flat) => ({
    key: flat.flatNumber,
    fullName: flat.residentName,
    username: `SEDMO-${flat.wing}${flat.flatNumber}`,
    email: `resident.${flat.flatNumber.toLowerCase()}@societyease-demo.test`,
    phone: `+91 90000 05${flat.flatNumber}`,
    role: flat.role,
    flatNumber: flat.flatNumber,
  })),
];

const paymentSpecs = [
  { key: 'A101-paid', flatNumber: '101', status: 'completed', offlineMode: 'upi', transactionReference: 'DEMO-SEDMO-UTR-001' },
  { key: 'A102-pending', flatNumber: '102', status: 'pending_verification', offlineMode: 'bank_transfer', transactionReference: 'DEMO-SEDMO-UTR-002' },
  { key: 'A103-rejected', flatNumber: '103', status: 'rejected', offlineMode: 'cheque', transactionReference: 'DEMO-SEDMO-CHQ-003', rejectionReason: 'Demo record: payment reference could not be confirmed.' },
  { key: 'A104-paid', flatNumber: '104', status: 'completed', offlineMode: 'cash', transactionReference: null },
];

const objectIdFor = (kind, key) => new mongoose.Types.ObjectId(
  crypto.createHash('sha256').update(`societyease-demo-v1:${SOCIAL_SALT}:${kind}:${key}`).digest('hex').slice(0, 24)
);
const SOCIAL_SALT = SOCIETY_CODE;
const asId = (kind, key) => objectIdFor(kind, key);

const societyId = asId('society', SOCIETY_CODE);
const demoConfig = {
  maintenanceMethod: 'by_bhk',
  bhkRates: [
    { bhkType: '1BHK', amount: 2000 },
    { bhkType: '2BHK', amount: 3000 },
  ],
  parkingPerSlot: 500,
  paymentCycle: 'monthly',
  dueDay: 10,
  interestRate: 1.5,
  gracePeriodDays: 5,
};

const demoShopMaintenanceConfig = {
  fixedMonthlyAmount: 4500,
  paymentCycle: 'monthly',
  dueDay: 10,
  interestRate: 1.5,
  gracePeriodDays: 5,
};

const legacyResidentialConfig = {
  maintenanceMethod: 'fixed_per_flat',
  fixedMonthlyAmount: 4000,
  bhkRates: [
    { bhkType: '1BHK', amount: 2000 },
    { bhkType: '2BHK', amount: 3000 },
  ],
  paymentCycle: 'monthly',
  interestRate: 1.5,
  gracePeriodDays: 2,
  parkingPerSlot: 500,
  dueDay: 10,
};

const legacyShopMaintenanceConfig = {
  fixedMonthlyAmount: null,
  paymentCycle: 'monthly',
  dueDay: 10,
  interestRate: null,
  gracePeriodDays: null,
};

const legacyPaidFlatNumbers = ['101', '102', '103'];

const shopSpecs = [
  { shopNumber: 'S-01', shopName: 'Palm Grove Grocers', ownerKey: 'shop-owner-a' },
  { shopNumber: 'S-02', shopName: 'Palm Grove Pharmacy', ownerKey: 'shop-owner-a' },
  { shopNumber: 'S-03', shopName: 'Palm Grove Tailors', ownerKey: 'shop-owner-b' },
];

const shopOwnerSpecs = [
  {
    key: 'shop-owner-a',
    username: 'SEDMO-SHOP-A',
    ownerName: 'Nisha Malhotra',
    contactEmail: 'shop.owner.a@societyease-demo.test',
    contactPhone: '+91 90000 06001',
    shopNumbers: ['S-01', 'S-02'],
  },
  {
    key: 'shop-owner-b',
    username: 'SEDMO-SHOP-B',
    ownerName: 'Kunal Bhatia',
    contactEmail: 'shop.owner.b@societyease-demo.test',
    contactPhone: '+91 90000 06002',
    shopNumbers: ['S-03'],
  },
];

const accountIds = new Map(accountSpecs.filter((account) => account.role === 'admin').map((account) => [account.key, asId('user', account.key)]));
const flatIds = new Map(flatSpecs.map((flat) => [flat.flatNumber, asId('flat', flat.flatNumber)]));
const profileIds = new Map(flatSpecs.map((flat) => [flat.flatNumber, asId('profile', flat.flatNumber)]));
const membershipIds = new Map(accountSpecs.filter((account) => account.role === 'admin').map((account) => [account.key, asId('membership', account.key)]));
const billIds = new Map(flatSpecs.map((flat) => [flat.flatNumber, asId('bill', flat.flatNumber)]));
const shopIds = new Map(shopSpecs.map((shop) => [shop.shopNumber, asId('shop', shop.shopNumber)]));
const shopProfileIds = new Map(shopOwnerSpecs.map((owner) => [owner.key, asId('shop-profile', owner.key)]));
const shopBillIds = new Map(shopSpecs.map((shop) => [shop.shopNumber, asId('bill', `shop-${shop.shopNumber}`)]));
const paymentIds = new Map(paymentSpecs.map((payment) => [payment.key, asId('payment', payment.key)]));

const isLegacyPaymentStage = (payments, receipts) => {
  const expectedReceiptKeys = new Set([
    `${billIds.get('101')}:maintenance`,
    `${billIds.get('102')}:maintenance`,
    `${billIds.get('102')}:parking`,
    `${billIds.get('103')}:maintenance`,
  ]);
  const actualReceiptKeys = new Set(
    receipts.map((receipt) => `${receipt.bill}:${receipt.chargeType}`)
  );
  return (
    payments.length === 3 &&
    payments.every((payment) =>
      payment.unitType === 'flat' &&
      payment.status === 'completed' &&
      legacyPaidFlatNumbers.some((flatNumber) =>
        String(payment.bill) === String(billIds.get(flatNumber))
      )
    ) &&
    new Set(payments.map((payment) => String(payment.bill))).size === 3 &&
    receipts.length === 4 &&
    receipts.every((receipt) => receipt.unitType === 'flat') &&
    actualReceiptKeys.size === expectedReceiptKeys.size &&
    [...expectedReceiptKeys].every((key) => actualReceiptKeys.has(key))
  );
};

const dueDateForCycle = (dueDay = demoConfig.dueDay) => new Date(
  BILLING_YEAR,
  BILLING_MONTH - 1,
  dueDay,
  23,
  59,
  59,
  999
);

const normalizedResidentialConfig = (config = {}) => ({
  maintenanceMethod: config.maintenanceMethod ?? null,
  fixedMonthlyAmount: config.fixedMonthlyAmount ?? null,
  bhkRates: (config.bhkRates || [])
    .map((rate) => ({ bhkType: rate.bhkType, amount: rate.amount }))
    .sort((left, right) => left.bhkType.localeCompare(right.bhkType)),
  paymentCycle: config.paymentCycle ?? null,
  interestRate: config.interestRate ?? null,
  gracePeriodDays: config.gracePeriodDays ?? null,
  parkingPerSlot: config.parkingPerSlot ?? null,
  dueDay: config.dueDay ?? null,
});

const normalizedShopMaintenanceConfig = (config = {}) => ({
  fixedMonthlyAmount: config.fixedMonthlyAmount ?? null,
  paymentCycle: config.paymentCycle ?? null,
  dueDay: config.dueDay ?? null,
  interestRate: config.interestRate ?? null,
  gracePeriodDays: config.gracePeriodDays ?? null,
});

const sameConfig = (actual, expected, normalizer) =>
  JSON.stringify(normalizer(actual)) === JSON.stringify(normalizer(expected));

const buildUsers = (passwordHash) => accountSpecs.filter((account) => account.role === 'admin').map((account) => new User({
  _id: accountIds.get(account.key),
  fullName: account.fullName,
  username: account.username,
  email: account.email,
  phone: account.phone,
  passwordHash,
  isActive: true,
}));

const buildSociety = (activationCodeHash = null) => new Society({
  _id: societyId,
  name: SOCIETY_NAME,
  code: SOCIETY_CODE,
  registrationNumber: null,
  address: '12 Palm Grove Road, Demo Layout',
  city: 'Pune',
  state: 'Maharashtra',
  pincode: '411045',
  totalWings: 1,
  wings: ['A'],
  totalFlats: flatSpecs.length,
  totalShops: shopSpecs.length,
  maintenanceConfig: demoConfig,
  shopMaintenanceConfig: demoShopMaintenanceConfig,
  activationCodeHash,
  activationCodeEnabled: Boolean(activationCodeHash),
});

const buildFlats = () => flatSpecs.map((flat) => new Flat({
  _id: flatIds.get(flat.flatNumber),
  society: societyId,
  wing: flat.wing,
  flatNumber: flat.flatNumber,
  floor: flat.floor,
  areaSqFt: flat.areaSqFt,
  flatType: flat.flatType,
  parkingNumber: flat.parkingNumber,
  parkingDetails: flat.parkingNumber ? `Allocated slot ${flat.parkingNumber}` : null,
}));

const buildShops = () => shopSpecs.map((shop) => new Shop({
  _id: shopIds.get(shop.shopNumber),
  society: societyId,
  shopNumber: shop.shopNumber,
  shopName: shop.shopName,
  isActive: true,
}));

const buildProfiles = () => flatSpecs.map((flat) => {
  const account = accountSpecs.find((item) => item.flatNumber === flat.flatNumber);
  return new ResidentProfile({
    _id: profileIds.get(flat.flatNumber),
    society: societyId,
    flat: flatIds.get(flat.flatNumber),
    username: account.username,
    assignedMembershipRole: flat.role,
    residentName: flat.residentName,
    ownerName: flat.residentName,
    contactEmail: account.email,
    contactPhone: account.phone,
    user: null,
    status: 'eligible',
    activatedAt: null,
  });
});

const buildShopProfiles = () => shopOwnerSpecs.map((owner) => new ShopProfile({
  _id: shopProfileIds.get(owner.key),
  society: societyId,
  shops: owner.shopNumbers.map((shopNumber) => shopIds.get(shopNumber)),
  username: owner.username,
  assignedMembershipRole: 'shop_owner',
  ownerName: owner.ownerName,
  contactEmail: owner.contactEmail,
  contactPhone: owner.contactPhone,
  user: null,
  status: 'eligible',
  activatedAt: null,
}));

const buildMemberships = () => accountSpecs.filter((account) => account.role === 'admin').map((account) => {
  const membership = new Membership({
    _id: membershipIds.get(account.key),
    user: accountIds.get(account.key),
    society: societyId,
    flat: account.flatNumber ? flatIds.get(account.flatNumber) : null,
    role: account.role,
    roles: normalizeMembershipRoles(account.role, [account.role]),
    status: 'active',
    activatedAt: new Date('2026-12-06T00:00:00.000Z'),
  });
  membership.$locals.authorizedOperation = true;
  return membership;
});

const expectedReceiptSpecs = () =>
  paymentSpecs
    .filter((item) => item.status === 'completed')
    .flatMap((item) => {
      const flat = flatSpecs.find((entry) => entry.flatNumber === item.flatNumber);
      return [
        { key: item.key, chargeType: 'maintenance' },
        ...(flat?.parkingNumber ? [{ key: item.key, chargeType: 'parking' }] : []),
      ];
    });

const buildBills = (flats) => {
  const now = new Date('2026-12-06T00:00:00.000Z');
  const dueDate = dueDateForCycle();
  const calculationConfig = toMaintenanceConfigDTO({ maintenanceConfig: demoConfig });
  return flats.map((flat) => {
    const calculation = calculateBillCharges(flat, calculationConfig);
    const flatLabel = `${flat.wing}${flat.flatNumber}`.replace(/[^a-zA-Z0-9-]/g, '');
    return new Bill({
      _id: billIds.get(flat.flatNumber),
      society: societyId,
      unitType: 'flat',
      flat: flat._id,
      shop: null,
      billingMonth: BILLING_MONTH,
      billingYear: BILLING_YEAR,
      billNumber: `BILL-${BILLING_YEAR}${String(BILLING_MONTH).padStart(2, '0')}-${flatLabel}`,
      chargeBreakdown: calculation.chargeBreakdown,
      totalAmount: calculation.totalAmount,
      dueDate,
      billingCalculationSnapshot: {
        ...calculation.billingCalculationSnapshot,
        configVersion: 1,
        calculatedAt: now.toISOString(),
      },
      status: dueDate < now ? 'overdue' : 'unpaid',
    });
  });
};

const buildShopBills = (shops) => {
  const now = new Date('2026-12-06T00:00:00.000Z');
  const dueDate = dueDateForCycle(demoShopMaintenanceConfig.dueDay);
  const amount = demoShopMaintenanceConfig.fixedMonthlyAmount;
  return shops.map((shop) => {
    const shopLabel = shop.shopNumber.replace(/[^a-zA-Z0-9-]/g, '');
    return new Bill({
      _id: shopBillIds.get(shop.shopNumber),
      society: societyId,
      unitType: 'shop',
      flat: null,
      shop: shop._id,
      billingMonth: BILLING_MONTH,
      billingYear: BILLING_YEAR,
      billNumber: `SBILL-${BILLING_YEAR}${String(BILLING_MONTH).padStart(2, '0')}-${shopLabel}`,
      chargeBreakdown: {
        maintenance: amount,
        water: 0,
        sinkingFund: 0,
        repairFund: 0,
        parking: 0,
        other: 0,
      },
      totalAmount: amount,
      dueDate,
      billingCalculationSnapshot: {
        areaSqFt: null,
        rates: {
          maintenanceMethod: 'fixed_per_shop',
          fixedMonthlyAmount: amount,
          bhkRates: [],
          parkingPerSlot: 0,
          dueDay: demoShopMaintenanceConfig.dueDay,
          interestRate: demoShopMaintenanceConfig.interestRate,
          gracePeriodDays: demoShopMaintenanceConfig.gracePeriodDays,
          interestEnabled: false,
        },
        configVersion: 1,
        calculatedAt: now.toISOString(),
      },
      status: dueDate < now ? 'overdue' : 'unpaid',
    });
  });
};

const validateDocuments = async (documents) => {
  for (const doc of documents) await doc.validate();
};

const validatePendingPaymentAndTransition = async (payment) => {
  const targetStatus = payment.status;
  const verification = payment.verification.toObject();
  payment.status = 'pending_verification';
  payment.verification = {};
  await payment.validate();
  payment.$isNew = false;
  payment.status = targetStatus;
  payment.verification = verification;
  await payment.validate();
  payment.$isNew = true;
};

const buildPlan = async ({ hashPasswords = false, activationCodeHash = null } = {}) => {
  const passwordHash = hashPasswords
    ? await hashPassword(DEMO_PASSWORD)
    : 'dry-run-only-placeholder-hash';
  const users = buildUsers(passwordHash);
  const society = buildSociety(activationCodeHash);
  const flats = buildFlats();
  const shops = buildShops();
  const profiles = buildProfiles();
  const shopProfiles = buildShopProfiles();
  const memberships = buildMemberships();
  const bills = [...buildBills(flats), ...buildShopBills(shops)];
  // Profiles must remain unclaimed so residents can activate through the app.
  // Resident payment rows need activated User IDs, so they are deferred.
  const payments = [];
  const receipts = [];
  await validateDocuments([
    society,
    ...users,
    ...flats,
    ...shops,
    ...profiles,
    ...shopProfiles,
    ...memberships,
    ...bills,
    ...receipts,
  ]);

  return {
    society,
    users,
    flats,
    shops,
    profiles,
    shopProfiles,
    memberships,
    bills,
    payments,
    receipts,
  };
};

const buildActivatedPaymentPlan = async () => {
  const [profiles, bills] = await Promise.all([
    ResidentProfile.find({ society: societyId }).select('_id flat username user status'),
    Bill.find({ society: societyId, unitType: 'flat', billingMonth: BILLING_MONTH, billingYear: BILLING_YEAR }),
  ]);
  const profileByFlat = new Map(profiles.map((profile) => [String(profile.flat), profile]));
  const billByFlat = new Map(bills.map((bill) => [String(bill.flat), bill]));
  const treasurerProfile = profiles.find((profile) => profile.username === 'SEDMO-A102');
  if (
    !treasurerProfile?.user ||
    treasurerProfile.status !== 'active' ||
    profiles.length !== flatSpecs.length ||
    bills.length !== flatSpecs.length ||
    bills.some((bill) => bill.status !== 'overdue')
  ) {
    throw new Error('All 12 residents must finish activation before demo payments can be seeded.');
  }
  const receiptIds = expectedReceiptSpecs().map((entry) =>
    asId('receipt', `${entry.key}-${entry.chargeType}`)
  );
  if (
    await Payment.exists({ _id: { $in: [...paymentIds.values()] } }) ||
    await Receipt.exists({ _id: { $in: receiptIds } })
  ) {
    throw new Error('Refusing to continue: one or more deterministic payment or receipt IDs already exist.');
  }

  const payments = paymentSpecs.map((spec) => {
    const flat = flatSpecs.find((entry) => entry.flatNumber === spec.flatNumber);
    const profile = profileByFlat.get(String(flatIds.get(spec.flatNumber)));
    const bill = billByFlat.get(String(flatIds.get(spec.flatNumber)));
    if (!profile?.user || profile.status !== 'active' || !bill) {
      throw new Error(`Resident ${profile?.username || spec.flatNumber} must be activated before its payment can be seeded.`);
    }
    const payment = new Payment({
      _id: paymentIds.get(spec.key),
      society: societyId,
      unitType: 'flat',
      flat: bill.flat,
      shop: null,
      bill: bill._id,
      payer: profile.user,
      paymentMethod: 'offline',
      offlineMode: spec.offlineMode,
      amount: bill.totalAmount,
      transactionReference: spec.transactionReference,
      status: spec.status,
      verification: spec.status === 'completed'
        ? { verifiedBy: treasurerProfile.user, verificationDate: new Date('2026-12-06T00:00:00.000Z') }
        : spec.status === 'rejected'
          ? { rejectionReason: spec.rejectionReason }
          : {},
    });
    return { key: spec.key, flatNumber: flat.flatNumber, status: spec.status, doc: payment };
  });
  const receipts = [];
  for (const spec of paymentSpecs.filter((item) => item.status === 'completed')) {
    const bill = billByFlat.get(String(flatIds.get(spec.flatNumber)));
    const payment = payments.find((item) => item.key === spec.key).doc;
    const parkingAmount = bill.chargeBreakdown.parking || 0;
    const maintenanceAmount = bill.totalAmount - parkingAmount;
    const charges = [];
    if (maintenanceAmount > 0) charges.push({ chargeType: 'maintenance', amountReceived: maintenanceAmount });
    if (parkingAmount > 0) charges.push({ chargeType: 'parking', amountReceived: parkingAmount });
    for (const charge of charges) {
      const key = `${spec.key}-${charge.chargeType}`;
      receipts.push(new Receipt({
        _id: asId('receipt', key),
        society: societyId,
        unitType: 'flat',
        flat: bill.flat,
        shop: null,
        bill: bill._id,
        payment: payment._id,
        chargeType: charge.chargeType,
        receiptNumber: `RCT-${bill.billNumber}-${charge.chargeType === 'parking' ? 'P' : 'M'}`,
        amountReceived: charge.amountReceived,
        paymentDate: new Date('2026-12-06T00:00:00.000Z'),
        issuedAt: new Date('2026-12-06T00:00:00.000Z'),
      }));
    }
  }
  for (const item of payments) await validatePendingPaymentAndTransition(item.doc);
  await validateDocuments(receipts);
  return { payments, receipts };
};

const plannedIdSets = (plan) => ({
  society: [String(plan.society._id)],
  users: plan.users.map((doc) => String(doc._id)),
  flats: plan.flats.map((doc) => String(doc._id)),
  shops: plan.shops.map((doc) => String(doc._id)),
  profiles: plan.profiles.map((doc) => String(doc._id)),
  shopProfiles: plan.shopProfiles.map((doc) => String(doc._id)),
  memberships: plan.memberships.map((doc) => String(doc._id)),
  bills: plan.bills.map((doc) => String(doc._id)),
  payments: plan.payments.map((entry) => String(entry.doc._id)),
  receipts: plan.receipts.map((doc) => String(doc._id)),
});

const existingCount = (Model, query) => Model.countDocuments(query);

const describeBills = (bills, unitType) => {
  const flatNumberById = new Map(
    flatSpecs.map((flat) => [String(flatIds.get(flat.flatNumber)), flat.flatNumber])
  );
  const shopNumberById = new Map(
    shopSpecs.map((shop) => [String(shopIds.get(shop.shopNumber)), shop.shopNumber])
  );
  return bills
    .filter((bill) => bill.unitType === unitType)
    .map((bill) => ({
      id: String(bill._id),
      unitType: bill.unitType,
      flat: flatNumberById.get(String(bill.flat)) || null,
      shop: shopNumberById.get(String(bill.shop)) || null,
      billingMonth: bill.billingMonth,
      billingYear: bill.billingYear,
      status: bill.status,
    }))
    .sort((left, right) =>
      String(left.flat || left.shop || '').localeCompare(String(right.flat || right.shop || ''))
    );
};

const isCompleteExistingSeed = async (plan) => {
  const ids = plannedIdSets(plan);
  const byId = await Society.findById(ids.society[0]).select('_id code name totalFlats totalShops maintenanceConfig shopMaintenanceConfig activationCodeEnabled +activationCodeHash');
  const byCode = await Society.findOne({ code: SOCIETY_CODE }).select('_id code name');
  if (!byId && !byCode) return false;
  const isLegacyShopExtensionCandidate = byId?.totalShops === 0;
  if (!byId || !byCode || String(byId._id) !== ids.society[0] || String(byCode._id) !== ids.society[0] || byId.code !== SOCIETY_CODE || byId.name !== SOCIETY_NAME || byId.totalFlats !== flatSpecs.length || (!isLegacyShopExtensionCandidate && byId.totalShops !== shopSpecs.length) || !byId.activationCodeEnabled || !/^[a-f0-9]{64}$/.test(byId.activationCodeHash || '')) {
    throw new Error(`Refusing to continue: society code ${SOCIETY_CODE} or proposed Society ID already belongs to different or incomplete data.`);
  }

  const [adminUser, adminMembership, flats, shops, profiles, shopProfiles, bills, payments, receipts, memberships] = await Promise.all([
    User.findById(ids.users[0]).select('_id username isActive'),
    Membership.findOne({ society: societyId, _id: ids.memberships[0] }).select('_id user flat shops role roles status'),
    Flat.find({ society: societyId }).select('_id'),
    Shop.find({ society: societyId }).select('_id shopNumber shopName isActive'),
    ResidentProfile.find({ society: societyId }).select('_id flat username user status'),
    ShopProfile.find({ society: societyId }).select('_id shops username assignedMembershipRole ownerName contactEmail contactPhone user status'),
    Bill.find({ society: societyId }).select('_id unitType flat shop billingMonth billingYear status'),
    Payment.find({ society: societyId }).select('_id unitType status bill'),
    Receipt.find({ society: societyId }).select('_id unitType bill chargeType'),
    Membership.find({ society: societyId }).select('_id user flat shops role roles status'),
  ]);
  const adminRoles = Array.isArray(adminMembership?.roles) ? adminMembership.roles : [];
  if (
    !adminUser ||
    adminUser.username !== 'SEDMO-ADMIN' ||
    !adminUser.isActive ||
    !adminMembership ||
    String(adminMembership.user) !== String(adminUser._id) ||
    adminMembership.role !== 'admin' ||
    !adminRoles.includes('admin') ||
    adminMembership.status !== 'active' ||
    adminMembership.flat != null ||
    (Array.isArray(adminMembership.shops) && adminMembership.shops.length > 0)
  ) {
    throw new Error(`Refusing to continue: ${SOCIETY_CODE} administrator records do not match the seed.`);
  }
  if (isLegacyShopExtensionCandidate) {
    const expectedFlatIds = new Set(
      flatSpecs.map((flat) => String(flatIds.get(flat.flatNumber)))
    );
    const expectedProfileById = new Map(
      flatSpecs.map((flat) => [String(profileIds.get(flat.flatNumber)), flat])
    );
    const expectedBillById = new Map(
      flatSpecs.map((flat) => [String(billIds.get(flat.flatNumber)), flat])
    );
    const activeProfiles = profiles.filter((profile) => profile.status === 'active');
    const eligibleProfiles = profiles.filter((profile) => profile.status === 'eligible');
    const activatedUserIds = activeProfiles.map((profile) => profile.user).filter(Boolean);
    const activatedUsers = await User.find({ _id: { $in: activatedUserIds } })
      .select('_id username isActive');
    const activatedMemberships = memberships.filter((membership) =>
      activatedUserIds.some((userId) => String(userId) === String(membership.user))
    );
    const usersById = new Map(activatedUsers.map((user) => [String(user._id), user]));
    const membershipsByUserId = new Map(
      activatedMemberships.map((membership) => [String(membership.user), membership])
    );
    const legacyBillsMatch =
      bills.length === flatSpecs.length &&
      bills.every((bill) => {
        const flat = expectedBillById.get(String(bill._id));
        const expectedFlatId = flat ? String(flatIds.get(flat.flatNumber)) : null;
        const expectedStatus = flat && legacyPaidFlatNumbers.includes(flat.flatNumber)
          ? 'paid'
          : 'overdue';
        return (
          bill.unitType === 'flat' &&
          flat &&
          String(bill.flat) === expectedFlatId &&
          bill.shop == null &&
          bill.billingMonth === BILLING_MONTH &&
          bill.billingYear === BILLING_YEAR &&
          bill.status === expectedStatus
        );
      });
    const legacyProfilesMatch =
      profiles.length === flatSpecs.length &&
      activeProfiles.length === legacyPaidFlatNumbers.length &&
      eligibleProfiles.length === flatSpecs.length - legacyPaidFlatNumbers.length &&
      profiles.every((profile) => {
        const flat = expectedProfileById.get(String(profile._id));
        return (
          flat &&
          profile.username === `SEDMO-${flat.wing}${flat.flatNumber}` &&
          String(profile.flat) === String(flatIds.get(flat.flatNumber)) &&
          ((profile.status === 'eligible' && profile.user == null) ||
            (profile.status === 'active' && profile.user != null))
        );
      });
    const activatedAccountsMatch =
      activeProfiles.every((profile) => {
        const flat = expectedProfileById.get(String(profile._id));
        const user = usersById.get(String(profile.user));
        const membership = membershipsByUserId.get(String(profile.user));
        const expectedRole = flat?.role;
        const expectedRoles = normalizeMembershipRoles(expectedRole, [expectedRole]);
        return (
          flat &&
          user?.isActive === true &&
          user.username === profile.username &&
          membership?.status === 'active' &&
          membership.role === expectedRole &&
          expectedRoles.every((roleName) => membership.roles?.includes(roleName)) &&
          String(membership.flat) === String(profile.flat)
        );
      }) &&
      new Set(
        activeProfiles.map((profile) => String(profile.flat))
      ).size === legacyPaidFlatNumbers.length &&
      legacyPaidFlatNumbers.every((flatNumber) =>
        activeProfiles.some((profile) =>
          String(profile.flat) === String(flatIds.get(flatNumber))
        )
      ) &&
      activatedUsers.length === activeProfiles.length &&
      activatedMemberships.length === activeProfiles.length &&
      memberships.length === activeProfiles.length + 1;
    const legacyPaymentStageSeeded = isLegacyPaymentStage(payments, receipts);
    if (
      !sameConfig(byId.maintenanceConfig, legacyResidentialConfig, normalizedResidentialConfig) ||
      !sameConfig(byId.shopMaintenanceConfig, legacyShopMaintenanceConfig, normalizedShopMaintenanceConfig) ||
      flats.length !== flatSpecs.length ||
      shops.length !== 0 ||
      shopProfiles.length !== 0 ||
      !flats.every((flat) => expectedFlatIds.has(String(flat._id))) ||
      !legacyProfilesMatch ||
      !activatedAccountsMatch ||
      !legacyBillsMatch ||
      !legacyPaymentStageSeeded
    ) {
      throw new Error(`Refusing to continue: ${SOCIETY_CODE} is not the recognized legacy residential seed.`);
    }
    return {
      alreadySeeded: true,
      legacyShopExtensionRequired: true,
      activatedResidents: activeProfiles.length,
      legacyPaymentStageSeeded,
      existingResidentialBills: describeBills(bills, 'flat'),
      existingShopBills: describeBills(bills, 'shop'),
      existingRecordCounts: {
        societies: 1,
        users: activatedUsers.length + 1,
        flats: flats.length,
        shops: 0,
        memberships: memberships.length,
        residentProfiles: profiles.length,
        shopProfiles: 0,
        bills: bills.length,
        residentialBills: bills.length,
        shopBills: 0,
        payments: payments.length,
        receipts: receipts.length,
      },
      profileStates: profiles.map((profile) => ({
        username: profile.username,
        status: profile.status,
      })),
      preservedRecordCounts: {
        societies: 1,
        users: activatedUsers.length + 1,
        flats: flats.length,
        residentProfiles: profiles.length,
        memberships: memberships.length,
        residentialBills: bills.length,
        payments: payments.length,
        receipts: receipts.length,
      },
    };
  }
  if (
    flats.length !== flatSpecs.length ||
    shops.length !== shopSpecs.length ||
    profiles.length !== flatSpecs.length ||
    shopProfiles.length !== shopOwnerSpecs.length ||
    bills.length !== flatSpecs.length + shopSpecs.length
  ) {
    throw new Error(`Refusing to continue: ${SOCIETY_CODE} has unexpected shops, ShopProfiles, flats or bills.`);
  }
  const expectedShopById = new Map(
    shopSpecs.map((shop) => [String(shopIds.get(shop.shopNumber)), shop])
  );
  const expectedProfileById = new Map(flatSpecs.map((flat) => [String(profileIds.get(flat.flatNumber)), flat]));
  const expectedShopProfileById = new Map(
    shopOwnerSpecs.map((owner) => [String(shopProfileIds.get(owner.key)), owner])
  );
  const expectedFlatIds = new Set(flatSpecs.map((flat) => String(flatIds.get(flat.flatNumber))));
  const expectedFlatBillIds = new Set(flatSpecs.map((flat) => String(billIds.get(flat.flatNumber))));
  const expectedShopBillIds = new Set(shopSpecs.map((shop) => String(shopBillIds.get(shop.shopNumber))));
  const expectedFlatByBillId = new Map(
    flatSpecs.map((flat) => [String(billIds.get(flat.flatNumber)), String(flatIds.get(flat.flatNumber))])
  );
  const expectedShopByBillId = new Map(
    shopSpecs.map((shop) => [String(shopBillIds.get(shop.shopNumber)), String(shopIds.get(shop.shopNumber))])
  );
  if (
    flats.some((flat) => !expectedFlatIds.has(String(flat._id))) ||
    shops.some(
      (shop) =>
        !expectedShopById.has(String(shop._id)) ||
        shop.shopNumber !== expectedShopById.get(String(shop._id)).shopNumber ||
        shop.shopName !== expectedShopById.get(String(shop._id)).shopName ||
        shop.isActive !== true
    ) ||
    bills.some(
      (bill) =>
        bill.billingMonth !== BILLING_MONTH ||
        bill.billingYear !== BILLING_YEAR ||
        (bill.unitType === 'flat' &&
          (!expectedFlatBillIds.has(String(bill._id)) ||
            String(bill.flat) !== expectedFlatByBillId.get(String(bill._id)) ||
            bill.shop != null)) ||
        (bill.unitType === 'shop' &&
          (!expectedShopBillIds.has(String(bill._id)) ||
            String(bill.shop) !== expectedShopByBillId.get(String(bill._id)) ||
            bill.flat != null)) ||
        !['flat', 'shop'].includes(bill.unitType)
    )
  ) {
    throw new Error(`Refusing to continue: ${SOCIETY_CODE} flat or bill IDs do not match the planned seed.`);
  }
  for (const profile of shopProfiles) {
    const spec = expectedShopProfileById.get(String(profile._id));
    const expectedShopProfileIds = spec?.shopNumbers.map((shopNumber) => String(shopIds.get(shopNumber))) || [];
    const actualShopProfileIds = (profile.shops || []).map((shop) => String(shop._id || shop));
    if (
      !spec ||
      profile.username !== spec.username ||
      profile.assignedMembershipRole !== 'shop_owner' ||
      profile.ownerName !== spec.ownerName ||
      profile.status !== 'eligible' ||
      profile.user != null ||
      actualShopProfileIds.length !== expectedShopProfileIds.length ||
      expectedShopProfileIds.some((shopId) => !actualShopProfileIds.includes(shopId))
    ) {
      throw new Error(`Refusing to continue: a ShopProfile does not match the expected seed for ${SOCIETY_CODE}.`);
    }
  }
  let activatedResidents = 0;
  let linkedResidents = 0;
  for (const profile of profiles) {
    const spec = expectedProfileById.get(String(profile._id));
    if (!spec || profile.username !== `SEDMO-${spec.wing}${spec.flatNumber}` || String(profile.flat) !== String(flatIds.get(spec.flatNumber))) {
      throw new Error(`Refusing to continue: a resident profile does not match the expected seed for ${SOCIETY_CODE}.`);
    }
    if (profile.status === 'eligible' && !profile.user) continue;
    if (['active', 'suspended'].includes(profile.status) && profile.user) {
      linkedResidents += 1;
      if (profile.status === 'active') activatedResidents += 1;
      continue;
    }
    throw new Error(`Refusing to continue: resident profile ${profile.username} has an invalid activation state.`);
  }
  const activatedProfiles = profiles.filter((profile) => profile.user);
  const [residentUsers, residentMemberships] = await Promise.all([
    User.find({ _id: { $in: activatedProfiles.map((profile) => profile.user) } }).select('_id username isActive'),
    Membership.find({ society: societyId, user: { $in: activatedProfiles.map((profile) => profile.user) } }).select('user flat shops role roles status'),
  ]);
  const usersById = new Map(residentUsers.map((user) => [String(user._id), user]));
  const membershipsById = new Map(residentMemberships.map((membership) => [String(membership.user), membership]));
  for (const profile of activatedProfiles) {
    const user = usersById.get(String(profile.user));
    const membership = membershipsById.get(String(profile.user));
    const expectedRole = expectedProfileById.get(String(profile._id)).role;
    const expectedRoles = normalizeMembershipRoles(expectedRole, [expectedRole]);
    const membershipRoles = Array.isArray(membership?.roles) ? membership.roles : [];
    const hasExpectedRoles = expectedRoles.every((roleName) => membershipRoles.includes(roleName));
    if (
      !user ||
      !user.isActive ||
      user.username !== profile.username ||
      !membership ||
      membership.status !== 'active' ||
      membership.role !== expectedRole ||
      !hasExpectedRoles ||
      String(membership.flat) !== String(profile.flat)
    ) {
      throw new Error(`Refusing to continue: activated account ${profile.username} or its membership does not match the seed.`);
    }
  }
  if (memberships.length !== linkedResidents + 1 || residentUsers.length !== linkedResidents || residentMemberships.length !== linkedResidents) {
    throw new Error(`Refusing to continue: activated resident users or memberships are incomplete for ${SOCIETY_CODE}.`);
  }
  const expectedPaymentIds = [...paymentIds.values()];
  const expectedReceipts = expectedReceiptSpecs();
  const expectedReceiptIds = expectedReceipts.map((entry) =>
    asId('receipt', `${entry.key}-${entry.chargeType}`)
  );
  const paymentCount = payments.length;
  const receiptCount = receipts.length;
  const [knownPayments, knownReceipts] = await Promise.all([
    Payment.countDocuments({ society: societyId, _id: { $in: expectedPaymentIds } }),
    Receipt.countDocuments({ society: societyId, _id: { $in: expectedReceiptIds } }),
  ]);
  const paymentStageSeeded =
    paymentCount === paymentSpecs.length &&
    receiptCount === expectedReceipts.length &&
    knownPayments === paymentSpecs.length &&
    knownReceipts === expectedReceipts.length;
  const paymentStageEmpty = paymentCount === 0 && receiptCount === 0;
  const legacyPaymentStageSeeded = isLegacyPaymentStage(payments, receipts);
  if (!paymentStageSeeded && !paymentStageEmpty && !legacyPaymentStageSeeded) {
    throw new Error(`Refusing to continue: ${SOCIETY_CODE} has partial or unexpected payment/receipt demo records.`);
  }
  return {
    alreadySeeded: true,
    activatedResidents,
    paymentStageSeeded,
    legacyPaymentStageSeeded,
    existingResidentialBills: describeBills(bills, 'flat'),
    existingShopBills: describeBills(bills, 'shop'),
    existingRecordCounts: {
      societies: 1,
      users: residentUsers.length + 1,
      flats: flats.length,
      shops: shops.length,
      memberships: memberships.length,
      residentProfiles: profiles.length,
      shopProfiles: shopProfiles.length,
      bills: bills.length,
      residentialBills: bills.filter((bill) => bill.unitType === 'flat').length,
      shopBills: bills.filter((bill) => bill.unitType === 'shop').length,
      payments: payments.length,
      receipts: receipts.length,
    },
    profileStates: profiles.map((profile) => ({ username: profile.username, status: profile.status })),
  };
};

const ensureIdsUnused = async (plan) => {
  const ids = plannedIdSets(plan);
  const checks = [
    [User, ids.users], [Flat, ids.flats], [Shop, ids.shops],
    [ResidentProfile, ids.profiles], [ShopProfile, ids.shopProfiles],
    [Membership, ids.memberships], [Bill, ids.bills], [Payment, ids.payments],
    [Receipt, ids.receipts], [AuditLog, []],
  ];
  for (const [Model, values] of checks) {
    if (values.length && await Model.exists({ _id: { $in: values } })) {
      throw new Error(`Refusing to continue: one or more proposed ${Model.modelName} IDs already exist.`);
    }
  }
  const emailOrUsername = accountSpecs.flatMap((account) => [
    { email: account.email }, { username: account.username },
  ]);
  if (await User.exists({ $or: emailOrUsername })) {
    throw new Error('Refusing to continue: a proposed demo email or username is already used by an existing account.');
  }
  if (await ResidentProfile.exists({ username: { $in: accountSpecs.filter((account) => account.flatNumber).map((account) => account.username) } })) {
    throw new Error('Refusing to continue: a proposed resident username already exists.');
  }
  if (await ShopProfile.exists({ username: { $in: shopOwnerSpecs.map((owner) => owner.username) } })) {
    throw new Error('Refusing to continue: a proposed ShopProfile username already exists.');
  }
  if (await Bill.exists({ society: societyId, billingMonth: BILLING_MONTH, billingYear: BILLING_YEAR })) {
    throw new Error('Refusing to continue: a bill already exists for the proposed society and sample month.');
  }
  if (
    await Flat.exists({ society: societyId }) ||
    await Shop.exists({ society: societyId }) ||
    await Membership.exists({ society: societyId }) ||
    await ResidentProfile.exists({ society: societyId }) ||
    await ShopProfile.exists({ society: societyId }) ||
    await Payment.exists({ society: societyId }) ||
    await Receipt.exists({ society: societyId }) ||
    await AuditLog.exists({ society: societyId })
  ) {
    throw new Error('Refusing to continue: related records already exist for the proposed Society ID.');
  }
};

const preflight = async (plan) => {
  const existing = await isCompleteExistingSeed(plan);
  if (existing) return existing;
  const idCollision = await Society.findById(societyId).select('_id code');
  if (idCollision) throw new Error('Refusing to continue: proposed Society ID is already occupied.');
  const codeCollision = await Society.findOne({ code: SOCIETY_CODE }).select('_id code');
  if (codeCollision) throw new Error(`Refusing to continue: society code ${SOCIETY_CODE} is already in use.`);
  await ensureIdsUnused(plan);
  return { alreadySeeded: false };
};

const withSessionTransaction = async (operation) => {
  const session = await mongoose.startSession();
  try {
    await session.withTransaction(operation);
  } finally {
    await session.endSession();
  }
};

const plainDocument = (doc) => doc.toObject({
  transform: false,
  getters: false,
  virtuals: false,
  depopulate: true,
});

const createFresh = async (Model, doc, session, prepare = () => {}) => {
  const freshDoc = new Model(plainDocument(doc));
  prepare(freshDoc);
  await freshDoc.save({ session });
  return freshDoc;
};

const saveAll = async (plan) => withSessionTransaction(async (session) => {
  // Build new Mongoose documents on each callback attempt. withTransaction may
  // retry after transient errors; reusing mutated documents could turn inserts
  // into updates after an aborted attempt.
  await createFresh(Society, plan.society, session);
  for (const doc of plan.users) await createFresh(User, doc, session);
  for (const doc of plan.flats) await createFresh(Flat, doc, session);
  for (const doc of plan.shops) await createFresh(Shop, doc, session);
  for (const doc of plan.profiles) await createFresh(ResidentProfile, doc, session);
  for (const doc of plan.shopProfiles) await createFresh(ShopProfile, doc, session);
  for (const doc of plan.memberships) {
    await createFresh(Membership, doc, session, (fresh) => {
      fresh.$locals.authorizedOperation = true;
    });
  }
  for (const doc of plan.bills) await createFresh(Bill, doc, session);
});

const saveShopExtension = async (plan) => withSessionTransaction(async (session) => {
  const society = await Society.findById(societyId).session(session);
  if (!society) throw new Error(`Cannot extend ${SOCIETY_CODE}: Society was not found.`);

  const [existingShops, existingShopProfiles, existingShopBills] = await Promise.all([
    Shop.find({ society: societyId }).session(session),
    ShopProfile.find({ society: societyId }).session(session),
    Bill.find({ society: societyId, unitType: 'shop' }).session(session),
  ]);
  if (existingShops.length || existingShopProfiles.length || existingShopBills.length) {
    throw new Error(
      `Refusing to extend ${SOCIETY_CODE}: Shop records already exist; no extension writes were made.`
    );
  }

  society.set('totalShops', shopSpecs.length);
  society.set('shopMaintenanceConfig', demoShopMaintenanceConfig);
  await society.save({ session });
  for (const doc of plan.shops) await createFresh(Shop, doc, session);
  for (const doc of plan.shopProfiles) await createFresh(ShopProfile, doc, session);
  for (const doc of plan.bills.filter((bill) => bill.unitType === 'shop')) {
    await createFresh(Bill, doc, session);
  }
});

const savePayments = async (plan) => withSessionTransaction(async (session) => {
  const treasurer = await Membership.findOne({
    society: societyId,
    status: 'active',
    $or: [{ role: 'treasurer' }, { roles: 'treasurer' }],
  }).select('user').session(session);
  if (!treasurer) throw new Error('An active demo treasurer is required to seed completed payment examples.');

  for (const item of plan.payments) {
    const payment = new Payment(plainDocument(item.doc));
    const finalStatus = item.status;
    const finalVerification = payment.verification.toObject();
    payment.status = 'pending_verification';
    payment.verification = {};
    await payment.save({ session });
    if (finalStatus !== 'pending_verification') {
      payment.status = finalStatus;
      payment.verification = finalVerification;
      await payment.save({ session });
    }

    if (finalStatus === 'completed') {
      const bill = await Bill.findOne({ society: societyId, unitType: 'flat', _id: payment.bill }).session(session);
      if (!bill || bill.status !== 'overdue') {
        throw new Error(`Bill for ${item.flatNumber} is missing or has changed; payment stage aborted.`);
      }
      bill.status = 'paid';
      await bill.save({ session });
      await AuditLog.create([{
        society: societyId,
        actor: treasurer.user,
        action: 'BILL_MARKED_PAID',
        entityType: 'Bill',
        entityId: bill._id,
        metadata: { paymentId: String(payment._id) },
      }], { session });
    }
  }
  for (const doc of plan.receipts) await createFresh(Receipt, doc, session);
});

const loadCliEnvironment = ({
  env = process.env,
  backendPath = backendDir,
  dotenvApi = dotenv,
} = {}) => {
  const explicitValues = Object.fromEntries(
    PRESERVED_CALLER_ENV_KEYS
      .filter((key) => env[key] !== undefined)
      .map((key) => [key, env[key]])
  );
  const baseOptions = env === process.env ? {} : { processEnv: env };
  dotenvApi.config({
    ...baseOptions,
    path: path.join(backendPath, '.env'),
    quiet: true,
  });
  dotenvApi.config({
    ...baseOptions,
    path: path.join(backendPath, '.env.test'),
    override: true,
    quiet: true,
  });
  for (const [key, value] of Object.entries(explicitValues)) {
    env[key] = value;
  }
  return env;
};

const databaseNameFromUri = (uri) => {
  try {
    return decodeURIComponent(new URL(uri).pathname.replace(/^\/+/, ''));
  } catch {
    return null;
  }
};

const ensureSafeEnvironment = (env = process.env) => {
  if (env.NODE_ENV !== 'test') {
    throw new Error(
      'Refusing to run: NODE_ENV must be "test" for isolated demo seeding.'
    );
  }
  if (env.MONGODB_TARGET_ENV !== 'development') {
    throw new Error(
      'Refusing to run: MONGODB_TARGET_ENV must be "development".'
    );
  }
  if (env.MONGODB_AUTO_INDEX !== 'false') {
    throw new Error(
      'Refusing to run: MONGODB_AUTO_INDEX must be "false".'
    );
  }
  if (env.MONGODB_DB_NAME !== APPROVED_TARGET_DB_NAME) {
    throw new Error(
      `Refusing to run against database "${env.MONGODB_DB_NAME || '(unset)'}": demo seeder only targets MONGODB_DB_NAME=${APPROVED_TARGET_DB_NAME} and will never fall back to test.`
    );
  }
  if (!env.MONGODB_URI || !String(env.MONGODB_URI).trim()) {
    throw new Error('MONGODB_URI must be configured in the environment.');
  }
  const uriDatabase = databaseNameFromUri(env.MONGODB_URI);
  if (uriDatabase === null) {
    throw new Error('MONGODB_URI is invalid.');
  }
  if (uriDatabase && uriDatabase !== APPROVED_TARGET_DB_NAME) {
    throw new Error(
      `Refusing to run: MONGODB_URI targets database "${uriDatabase}", but only empty database path or "${APPROVED_TARGET_DB_NAME}" is allowed.`
    );
  }
};

const assertConnectedDatabase = (connection) => {
  const dbName = connection?.db?.databaseName || connection?.name || null;
  if (dbName !== APPROVED_TARGET_DB_NAME) {
    throw new Error(
      `Refusing to continue: connected database is "${dbName || '(unknown)'}", expected "${APPROVED_TARGET_DB_NAME}".`
    );
  }
};

const inspectDatabaseIndexes = async (db, models = SEED_MODELS) => {
  if (!db || typeof db.listCollections !== 'function') {
    return {
      inspected: false,
      ready: false,
      missingCollections: [],
      missingIndexes: [],
    };
  }
  const collections = await db.listCollections().toArray();
  const existing = new Set(collections.map((entry) => entry.name));
  const missingCollections = [];
  const missingIndexes = [];

  for (const Model of models) {
    const collectionName = Model.collection.collectionName;
    const expected = Model.schema
      .indexes()
      .map(([key, options = {}]) => ({ key, ...options }));
    if (!existing.has(collectionName)) {
      missingCollections.push(collectionName);
      missingIndexes.push(
        ...expected.map(
          (index) => `${collectionName}:${index.name || JSON.stringify(index.key)}`
        )
      );
      continue;
    }
    const liveIndexes = await Model.collection.indexes();
    for (const expectedIndex of expected) {
      if (!liveIndexes.some((live) => sameIndexDefinition(expectedIndex, live))) {
        missingIndexes.push(
          `${collectionName}:${expectedIndex.name || JSON.stringify(expectedIndex.key)}`
        );
      }
    }
  }

  return {
    inspected: true,
    ready: missingCollections.length === 0 && missingIndexes.length === 0,
    missingCollections,
    missingIndexes,
  };
};

const parseArgs = (args) => {
  const known = new Set(['--dry-run', '--execute', '--confirm-code', '--confirm-database']);
  const options = {};
  for (let index = 0; index < args.length; index += 1) {
    const flag = args[index];
    if (!known.has(flag)) throw new Error(`Unknown option: ${flag}`);
    if (flag === '--dry-run' || flag === '--execute') {
      if (options[flag]) throw new Error(`${flag} was supplied more than once.`);
      options[flag] = true;
    } else {
      if (options[flag] !== undefined || !args[index + 1] || args[index + 1].startsWith('--')) throw new Error(`${flag} requires one value and may be supplied only once.`);
      options[flag] = args[index + 1];
      index += 1;
    }
  }
  if (options['--dry-run'] && options['--execute']) throw new Error('Choose either --dry-run or --execute.');
  if (options['--execute'] && (options['--confirm-code'] !== SOCIETY_CODE || options['--confirm-database'] !== APPROVED_TARGET_DB_NAME)) {
    throw new Error(`Actual execution requires --confirm-code ${SOCIETY_CODE} --confirm-database ${APPROVED_TARGET_DB_NAME}.`);
  }
  if (!options['--execute'] && (options['--confirm-code'] || options['--confirm-database'])) throw new Error('Confirmation flags are accepted only with --execute.');
  return { execute: options['--execute'] === true };
};

const RECORD_COUNT_KEYS = Object.freeze([
  'societies',
  'users',
  'flats',
  'shops',
  'memberships',
  'residentProfiles',
  'shopProfiles',
  'bills',
  'residentialBills',
  'shopBills',
  'payments',
  'receipts',
]);

const emptyRecordCounts = () => Object.fromEntries(
  RECORD_COUNT_KEYS.map((key) => [key, 0])
);

const addRecordCounts = (left, right) => Object.fromEntries(
  RECORD_COUNT_KEYS.map((key) => [key, (left[key] || 0) + (right[key] || 0)])
);

const reportRecordCounts = (plan, status) => {
  const existing = { ...emptyRecordCounts(), ...(status.existingRecordCounts || {}) };
  const planned = emptyRecordCounts();
  if (status.shopExtension) {
    planned.shops = plan.shops.length;
    planned.shopProfiles = plan.shopProfiles.length;
    planned.bills = plan.bills.filter((bill) => bill.unitType === 'shop').length;
    planned.shopBills = planned.bills;
  } else if (!status.alreadySeeded) {
    planned.societies = 1;
    planned.users = plan.users.length;
    planned.flats = plan.flats.length;
    planned.shops = plan.shops.length;
    planned.memberships = plan.memberships.length;
    planned.residentProfiles = plan.profiles.length;
    planned.shopProfiles = plan.shopProfiles.length;
    planned.bills = plan.bills.length;
    planned.residentialBills = plan.bills.filter((bill) => bill.unitType === 'flat').length;
    planned.shopBills = plan.bills.filter((bill) => bill.unitType === 'shop').length;
  } else if (status.paymentStage) {
    planned.payments = plan.payments.length;
    planned.receipts = plan.receipts.length;
  }
  return { existing, planned, projected: addRecordCounts(existing, planned) };
};

const printPlan = (plan, status, output = console.log) => {
  const adminAccount = accountSpecs.find((account) => account.role === 'admin');
  const flatNumberById = new Map(flatSpecs.map((flat) => [String(flatIds.get(flat.flatNumber)), flat.flatNumber]));
  const shopNumberById = new Map(shopSpecs.map((shop) => [String(shopIds.get(shop.shopNumber)), shop.shopNumber]));
  const plannedBill = (bill, statusOverride = null) => {
    const flatNumber = flatNumberById.get(String(bill.flat));
    const shopNumber = shopNumberById.get(String(bill.shop));
    const isCompleted = status.paymentStageSeeded
      ? paymentSpecs.some((payment) => payment.flatNumber === flatNumber && payment.status === 'completed')
      : plan.payments.some((payment) => payment.flatNumber === flatNumber && payment.status === 'completed');
    return {
      id: String(bill._id),
      unitType: bill.unitType,
      flat: flatNumber || null,
      shop: shopNumber || null,
      billNumber: bill.billNumber,
      status: statusOverride || (isCompleted ? 'paid' : bill.status),
      maintenance: bill.chargeBreakdown.maintenance,
      parking: bill.chargeBreakdown.parking,
      totalAmount: bill.totalAmount,
      dueDate: bill.dueDate.toISOString(),
    };
  };
  const existingResidentialBills = status.existingResidentialBills || [];
  const existingShopBills = status.existingShopBills || [];
  const newSeed = !status.alreadySeeded;
  const plannedResidentialBills = newSeed
    ? plan.bills.filter((bill) => bill.unitType === 'flat').map((bill) => plannedBill(bill))
    : [];
  const plannedShopBills = (status.shopExtension || newSeed)
    ? plan.bills.filter((bill) => bill.unitType === 'shop').map((bill) => plannedBill(bill))
    : [];
  const counts = reportRecordCounts(plan, status);
  const ids = plannedIdSets(plan);
  output(JSON.stringify({
    mode: status.shopExtension
      ? status.shopExtensionApplied
        ? 'shop-extension-execute'
        : 'shop-extension-dry-run-no-writes'
      : status.paymentStage
        ? status.execute ? 'payment-stage-execute' : 'payment-stage-dry-run-no-writes'
        : status.alreadySeeded ? 'already-seeded-no-op' : status.execute ? 'execute' : 'dry-run-no-writes',
    database: status.databaseName || process.env.MONGODB_DB_NAME,
    indexes: status.indexStatus?.inspected
      ? {
          ready: status.indexStatus.ready,
          missingCollections: status.indexStatus.missingCollections,
          missingIndexes: status.indexStatus.missingIndexes,
        }
      : undefined,
    society: {
      name: SOCIETY_NAME,
      code: SOCIETY_CODE,
      proposedId: String(societyId),
      configuration: status.shopExtension
        ? {
            preservedResidential: legacyResidentialConfig,
            shopMaintenance: demoShopMaintenanceConfig,
            totalShopsAfterExtension: shopSpecs.length,
          }
        : {
            residential: demoConfig,
            shopMaintenance: demoShopMaintenanceConfig,
          },
      activationCodeEnabled: true,
    },
    flats: flatSpecs.map(({ wing, flatNumber, floor, flatType, parkingNumber, areaSqFt, role }) => ({
      id: String(flatIds.get(flatNumber)),
      residentProfileId: String(profileIds.get(flatNumber)),
      billId: String(billIds.get(flatNumber)),
      wing, flatNumber, floor, flatType, parkingNumber: parkingNumber || 'none', areaSqFt,
      residentRole: role,
      profileStatus: status.profileStates?.find((entry) => entry.username === `${SOCIETY_CODE}-${wing}${flatNumber}`)?.status || 'eligible',
    })),
    users: [{
      id: ids.users[0],
      membershipId: ids.memberships[0],
      role: adminAccount.role,
      name: adminAccount.fullName,
      username: adminAccount.username,
      email: adminAccount.email,
    }],
    residentActivation: {
      activationCodeOutput: 'Omitted from all reports for safety.',
      activationCodeVisibleInThisRun: false,
      residents: flatSpecs.map((flat) => ({
        username: `${SOCIETY_CODE}-${flat.wing}${flat.flatNumber}`,
        assignedRole: flat.role,
        profileId: String(profileIds.get(flat.flatNumber)),
      })),
    shops: shopSpecs.map((shop) => ({
      id: String(shopIds.get(shop.shopNumber)),
      shopNumber: shop.shopNumber,
      shopName: shop.shopName,
      ownerUsername: shopOwnerSpecs.find((owner) => owner.key === shop.ownerKey)?.username,
    })),
    shopOwnerProfiles: shopOwnerSpecs.map((owner) => ({
      id: String(shopProfileIds.get(owner.key)),
      username: owner.username,
      ownerName: owner.ownerName,
      shopNumbers: owner.shopNumbers,
      status: 'eligible',
    })),
      instructions: 'Each resident enters their unique username and the shared activation code in the existing resident registration flow, then chooses a password.',
      registrationEnabled: (status.env || process.env).RESIDENT_ONBOARDING_ENABLED === 'true',
    },
    billingCycle: {
      month: BILLING_MONTH,
      year: BILLING_YEAR,
      existingResidentialBills,
      existingShopBills,
      plannedResidentialBills,
      plannedShopBills,
      projectedBills: [
        ...existingResidentialBills,
        ...existingShopBills,
        ...plannedResidentialBills,
        ...plannedShopBills,
      ],
    },
    shopExtension: status.shopExtension
      ? {
          additions: {
            shops: plan.shops.length,
            shopProfiles: plan.shopProfiles.length,
            shopBills: plan.bills.filter((bill) => bill.unitType === 'shop').length,
          },
          preservedRecordCounts: status.preservedRecordCounts,
          writes: status.execute
            ? 'Committed with Society configuration update in one MongoDB transaction.'
            : 'None. This run only validated the legacy state and planned the Shop additions.',
        }
      : undefined,
    paymentsAndReceipts: plan.payments.length
      ? {
          createdInThisStage: true,
          payments: plan.payments.map((item) => ({
            id: String(item.doc._id),
            unitType: item.doc.unitType,
            flat: item.flatNumber,
            status: item.status,
            amount: item.doc.amount,
            offlineMode: item.doc.offlineMode,
          })),
          receipts: plan.receipts.map((receipt) => ({
            id: String(receipt._id),
            unitType: receipt.unitType,
            receiptNumber: receipt.receiptNumber,
            chargeType: receipt.chargeType,
            amountReceived: receipt.amountReceived,
          })),
        }
      : status.paymentStageSeeded
        ? {
            alreadySeeded: true,
            createdInThisStage: false,
            existingPayments: paymentSpecs.length,
            existingReceipts: expectedReceiptSpecs().length,
          }
        : status.legacyPaymentStageSeeded
          ? {
              alreadyPreserved: true,
              createdInThisStage: false,
              existingPayments: 3,
              existingReceipts: 4,
              reason: 'Preserved legacy residential payment and receipt records; no Stage 2 changes are planned.',
            }
        : {
            createdInThisStage: false,
            reason: 'These rows require the resident User IDs created by activation. Rerun the seed after all 12 residents activate to create the payment and receipt examples.',
            examplesToCreateAfterActivation: paymentSpecs.map((payment) => ({
              flat: payment.flatNumber,
              status: payment.status,
              offlineMode: payment.offlineMode,
            })),
          },
    existingRecords: counts.existing,
    plannedAdditions: counts.planned,
    projectedRecords: counts.projected,
    recordCounts: counts.projected,
    preservedRecordCounts: status.preservedRecordCounts,
    seedStage: status.paymentStage ? 'payments-and-receipts-after-resident-activation' : 'society-resident-profiles-and-bills',
    writes: status.execute ? 'Committed in one MongoDB transaction.' : 'None. This run only validated models and performed read-only collision checks.',
  }, null, 2));
};

const run = async (
  argv = process.argv.slice(2),
  {
    env = process.env,
    connect = connectDB,
    disconnect = () => mongoose.disconnect(),
    getConnection = () => mongoose.connection,
    output = (message) => console.log(message),
    saveStage1 = saveAll,
    saveShopExtensionStage = saveShopExtension,
    saveStage2 = savePayments,
    preflightCheck = preflight,
    paymentPlanBuilder = buildActivatedPaymentPlan,
  } = {}
) => {
  const { execute } = parseArgs(argv);
  ensureSafeEnvironment(env);
  if (execute && env.RESIDENT_ONBOARDING_ENABLED !== 'true') {
    throw new Error(
      `Resident onboarding is disabled in the ${APPROVED_TARGET_DB_NAME} environment; enable RESIDENT_ONBOARDING_ENABLED=true before seeding activation-ready profiles.`
    );
  }
  await connect({ exitOnFailure: false, autoIndex: false, autoCreate: false });
  try {
    const connection = getConnection();
    assertConnectedDatabase(connection);
    const indexStatus = await inspectDatabaseIndexes(connection?.db);
    if (execute && indexStatus.inspected && !indexStatus.ready) {
      const missingSummary = indexStatus.missingCollections.length
        ? `missing collections: ${indexStatus.missingCollections.join(', ')}`
        : `missing indexes: ${indexStatus.missingIndexes.join(', ')}`;
      throw new Error(
        `Target database "${APPROVED_TARGET_DB_NAME}" is not initialized (${missingSummary}). Initialize collections and indexes first with: MONGODB_DB_NAME=${APPROVED_TARGET_DB_NAME} npm run db:init-indexes`
      );
    }
    const credentialHash = await hashPassword(DEMO_PASSWORD);
    const admin = accountSpecs.find((account) => account.role === 'admin');
    const login = validateLoginInput({ username: admin.username, password: DEMO_PASSWORD });
    if (login.username !== admin.username || !await verifyPassword(DEMO_PASSWORD, credentialHash)) {
      throw new Error('Demo administrator credentials did not pass the existing login validation and password verification.');
    }
    const activationHashForValidation = hashActivationCode(VALIDATION_ONLY_ACTIVATION_CODE);
    const activationChecks = flatSpecs.map((flat) => {
      const username = `SEDMO-${flat.wing}${flat.flatNumber}`;
      const registration = validateRegisterInput({
        username,
        activationCode: VALIDATION_ONLY_ACTIVATION_CODE,
        password: DEMO_PASSWORD,
        confirmPassword: DEMO_PASSWORD,
      });
      if (
        registration.username !== username ||
        !activationCodesMatch(VALIDATION_ONLY_ACTIVATION_CODE, activationHashForValidation)
      ) {
        throw new Error(`Resident activation validation failed for ${username}.`);
      }
      return username;
    });
    if (activationChecks.length !== flatSpecs.length) {
      throw new Error('Not all resident usernames passed the existing activation validation.');
    }
    let plan = await buildPlan({ activationCodeHash: activationHashForValidation });
    const status = await preflightCheck(plan);
    const baseContext = {
      ...status,
      databaseName: env.MONGODB_DB_NAME,
      indexStatus,
      env,
    };
    if (status.alreadySeeded) {
      if (status.legacyShopExtensionRequired) {
        const extensionStage = { ...baseContext, shopExtension: true };
        if (!execute) {
          printPlan(plan, { ...extensionStage, execute: false }, output);
          return;
        }
        await saveShopExtensionStage(plan);
        printPlan(
          plan,
          {
            ...extensionStage,
            execute: true,
            shopExtensionApplied: true,
          },
          output
        );
        return;
      }
      if (status.paymentStageSeeded) {
        printPlan(plan, { ...baseContext, execute: false }, output);
        return;
      }
      if (status.activatedResidents !== flatSpecs.length) {
        printPlan(plan, { ...baseContext, execute: false }, output);
        return;
      }
      const paymentPlan = await paymentPlanBuilder();
      plan = { ...plan, ...paymentPlan };
      const paymentStage = { ...baseContext, paymentStage: true };
      if (!execute) {
        printPlan(plan, { ...paymentStage, execute: false }, output);
        return;
      }
      await saveStage2(paymentPlan);
      printPlan(plan, { ...paymentStage, execute: true }, output);
      return;
    }
    if (!execute) {
      printPlan(plan, { ...baseContext, execute: false }, output);
      return;
    }
    // Generate only after dry-run/preflight and retain the code across any
    // transaction callback retries. Only the hash enters the Society document.
    const activationCode = generateActivationCode();
    plan = await buildPlan({
      hashPasswords: true,
      activationCodeHash: hashActivationCode(activationCode),
    });
    if (!plan.users.every((user) => user.passwordHash && user.passwordHash !== 'dry-run-only-placeholder-hash')) {
      throw new Error('Demo administrator password hashing failed.');
    }
    await saveStage1(plan);
    printPlan(
      plan,
      { ...baseContext, alreadySeeded: false, execute: true, activationCode },
      output
    );
  } finally {
    await disconnect();
  }
};

if (require.main === module) {
  loadCliEnvironment();
  run().catch((error) => {
    const uri = process.env.MONGODB_URI;
    const safeMessage = String(error.message || error)
      .replace(uri || '\u0000', '[configured MongoDB URI]')
      .replace(/mongodb(?:\+srv)?:\/\/[^\s]+/gi, '[configured MongoDB URI]')
      .replace(/SE-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}/gi, '[redacted activation code]');
    console.error(`Demo seed stopped safely: ${safeMessage}`);
    process.exitCode = 1;
  });
}

module.exports = {
  APPROVED_TARGET_DB_NAME,
  FORBIDDEN_DB_NAMES,
  SEED_MODELS,
  SOCIETY_CODE,
  SOCIETY_NAME,
  BILLING_MONTH,
  BILLING_YEAR,
  demoConfig,
  demoShopMaintenanceConfig,
  legacyResidentialConfig,
  legacyShopMaintenanceConfig,
  legacyPaidFlatNumbers,
  flatSpecs,
  shopSpecs,
  shopOwnerSpecs,
  paymentSpecs,
  expectedReceiptSpecs,
  loadCliEnvironment,
  ensureSafeEnvironment,
  assertConnectedDatabase,
  inspectDatabaseIndexes,
  buildPlan,
  buildActivatedPaymentPlan,
  saveAll,
  saveShopExtension,
  savePayments,
  preflight,
  isCompleteExistingSeed,
  ensureIdsUnused,
  parseArgs,
  printPlan,
  run,
};
