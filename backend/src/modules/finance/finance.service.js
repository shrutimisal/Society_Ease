const crypto = require('crypto');
const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const Society = require('../societies/society.model');
const Flat = require('../flats/flat.model');
const Shop = require('../shops/shop.model');
const Membership = require('../memberships/membership.model');
const Bill = require('../bills/bill.model');
const Payment = require('../payments/payment.model');
const Receipt = require('../receipts/receipt.model');
const AuditLog = require('../audit/auditLog.model');
const PaymentWebhookEvent = require('../payments/paymentWebhookEvent.model');
const RazorpayGateway = require('../payments/razorpay.service');
const { getRazorpayConfig } = require('../../config/razorpay');
const {
  toFlatDTO,
  toShopDTO,
  toBillDTO,
  toPaymentDTO,
  toReceiptDTO,
  toMaintenanceConfigDTO,
  toShopMaintenanceConfigDTO,
} = require('./finance.dto');

const RESIDENT_ROLE = 'resident';
const SHOP_OWNER_ROLE = 'shop_owner';
const DEFAULT_WEBHOOK_PROCESSING_TIMEOUT_MS = 5 * 60 * 1000;
const parseWebhookStaleTimeoutMs = (value) => {
  if (value === undefined || value === null || value === '') {
    return DEFAULT_WEBHOOK_PROCESSING_TIMEOUT_MS;
  }
  const parsed = Number(value);
  return Number.isFinite(parsed) && parsed >= 0
    ? parsed
    : DEFAULT_WEBHOOK_PROCESSING_TIMEOUT_MS;
};
const withSession = (query, session) =>
  session && typeof query?.session === 'function' ? query.session(session) : query;
const roundCurrency = (amount) => Math.round((amount + Number.EPSILON) * 100) / 100;
const idString = (value) => (value ? String(value?._id || value) : null);
const toPaise = (amount) => {
  const paise = Math.round((Number(amount) + Number.EPSILON) * 100);
  if (!Number.isSafeInteger(paise) || paise <= 0) {
    throw new AppError('The bill has an invalid payable amount', 409);
  }
  return paise;
};

const isSelfServiceUnitRole = (membership) =>
  membership.role === RESIDENT_ROLE || membership.role === SHOP_OWNER_ROLE;

const getOwnShopIds = (membership) => [
  ...new Set((membership.shopIds || []).map(idString).filter(Boolean)),
];

const assertShopOwnerShops = (membership) => {
  const shopIds = getOwnShopIds(membership);
  if (shopIds.length === 0) {
    throw new AppError('An active shop membership is required', 403);
  }
  return shopIds;
};

const assertResidentPaymentRole = (membership) => {
  if (membership.role === RESIDENT_ROLE) {
    return {
      flatId: assertResidentFlat(membership),
      shopIds: getOwnShopIds(membership),
    };
  }
  if (membership.role === SHOP_OWNER_ROLE) {
    return {
      flatId: null,
      shopIds: assertShopOwnerShops(membership),
    };
  }
  throw new AppError(
    'Select the Resident or Shop Owner role to make an online payment',
    403
  );
};

const gatewayUnavailable = () => {
  return new AppError(
    'Razorpay Test Mode is temporarily unavailable. Please retry without creating another payment.',
    503
  );
};

const assertResidentFlat = (membership) => {
  if (!membership.flatId) {
    throw new AppError('An active flat membership is required', 403);
  }
  return idString(membership.flatId);
};

const hasUnitAccess = (doc, membership) => {
  if (!isSelfServiceUnitRole(membership)) return true;
  if (membership.role === RESIDENT_ROLE) {
    const ownFlat = assertResidentFlat(membership);
    if (doc.shop) {
      return getOwnShopIds(membership).includes(idString(doc.shop));
    }
    return Boolean(doc.flat) && idString(doc.flat) === ownFlat;
  }
  const ownShops = assertShopOwnerShops(membership);
  return Boolean(doc.shop) && ownShops.includes(idString(doc.shop));
};

const buildUnitScopedQuery = ({ societyId, membership, filters = {} }) => {
  const query = { society: societyId };
  let unitOr = null;

  if (membership.role === RESIDENT_ROLE) {
    const ownFlat = assertResidentFlat(membership);
    const ownShops = getOwnShopIds(membership);

    if (filters.shopId) {
      if (filters.unitType === 'flat' || !ownShops.includes(filters.shopId)) {
        query.shop = null;
      } else {
        query.shop = filters.shopId;
      }
    } else if (filters.flatId) {
      if (filters.unitType === 'shop' || filters.flatId !== ownFlat) {
        query.flat = null;
      } else {
        query.flat = ownFlat;
      }
    } else if (filters.unitType === 'shop') {
      query.unitType = 'shop';
      query.shop =
        ownShops.length === 0
          ? null
          : ownShops.length === 1
            ? ownShops[0]
            : { $in: ownShops };
    } else if (filters.unitType === 'flat' || ownShops.length === 0) {
      query.flat = ownFlat;
    } else {
      unitOr = [{ flat: ownFlat }, { shop: { $in: ownShops } }];
    }
  } else if (membership.role === SHOP_OWNER_ROLE) {
    const ownShops = assertShopOwnerShops(membership);
    if (filters.flatId || filters.unitType === 'flat') {
      query.shop = null;
    } else if (filters.shopId) {
      query.shop = ownShops.includes(filters.shopId) ? filters.shopId : null;
    } else {
      query.shop = ownShops.length === 1 ? ownShops[0] : { $in: ownShops };
    }
  } else if (filters.flatId) {
    if (filters.unitType === 'shop') {
      query.flat = null;
    } else {
      query.flat = filters.flatId;
    }
  } else if (filters.shopId) {
    if (filters.unitType === 'flat') {
      query.shop = null;
    } else {
      query.shop = filters.shopId;
    }
  } else if (filters.unitType === 'shop') {
    query.unitType = 'shop';
  } else if (filters.unitType === 'flat') {
    unitOr = [
      { unitType: 'flat' },
      { unitType: { $exists: false }, flat: { $type: 'objectId' } },
    ];
  }

  return { query, unitOr };
};

const audit = ({ societyId, actorId, action, entityType, entityId, metadata }) =>
  AuditLog.create({
    society: societyId,
    actor: actorId,
    action,
    entityType,
    entityId,
    metadata,
  });

const listFlats = async ({ societyId, membership }) => {
  if (membership.role === SHOP_OWNER_ROLE) {
    assertShopOwnerShops(membership);
    return [];
  }
  const filter = { society: societyId };
  if (membership.role === RESIDENT_ROLE) {
    filter._id = assertResidentFlat(membership);
  }
  const flats = await Flat.find(filter).sort({ wing: 1, flatNumber: 1 });
  return flats.map(toFlatDTO);
};

const getFlat = async ({ societyId, flatId, membership }) => {
  if (membership.role === SHOP_OWNER_ROLE) {
    assertShopOwnerShops(membership);
    throw new AppError('Flat not found in this society', 404);
  }
  if (
    membership.role === RESIDENT_ROLE &&
    String(flatId) !== assertResidentFlat(membership)
  ) {
    throw new AppError('Flat not found in this society', 404);
  }
  const flat = await Flat.findOne({ _id: flatId, society: societyId });
  if (!flat) throw new AppError('Flat not found in this society', 404);
  return toFlatDTO(flat);
};

const listShops = async ({ societyId, membership, filters = {} }) => {
  const filter = { society: societyId };
  if (filters.isActive !== undefined) {
    filter.isActive = filters.isActive;
  }
  if (membership.role === RESIDENT_ROLE) {
    assertResidentFlat(membership);
    const ownShops = getOwnShopIds(membership);
    if (ownShops.length === 0) return [];
    filter._id = { $in: ownShops };
  } else if (membership.role === SHOP_OWNER_ROLE) {
    filter._id = { $in: assertShopOwnerShops(membership) };
  }
  const shops = await Shop.find(filter).sort({ shopNumber: 1 });
  return shops.map(toShopDTO);
};

const getShop = async ({ societyId, shopId, membership }) => {
  if (membership.role === RESIDENT_ROLE) {
    assertResidentFlat(membership);
    if (!getOwnShopIds(membership).includes(String(shopId))) {
      throw new AppError('Shop not found in this society', 404);
    }
  } else if (membership.role === SHOP_OWNER_ROLE) {
    if (!assertShopOwnerShops(membership).includes(String(shopId))) {
      throw new AppError('Shop not found in this society', 404);
    }
  }
  const shop = await Shop.findOne({ _id: shopId, society: societyId });
  if (!shop) throw new AppError('Shop not found in this society', 404);
  return toShopDTO(shop);
};

const createShop = async ({ societyId, actorId, payload }) => {
  let shop;
  try {
    shop = await Shop.create({
      society: societyId,
      ...payload,
    });
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError(
        'A shop with this shopNumber already exists in this society',
        409
      );
    }
    throw error;
  }
  await audit({
    societyId,
    actorId,
    action: 'SHOP_CREATED',
    entityType: 'Shop',
    entityId: shop._id,
    metadata: {
      shopNumber: shop.shopNumber,
      shopName: shop.shopName ?? null,
      isActive: shop.isActive !== false,
    },
  });
  return toShopDTO(shop);
};

const updateShop = async ({ societyId, shopId, actorId, updates }) => {
  const shop = await Shop.findOne({ _id: shopId, society: societyId });
  if (!shop) throw new AppError('Shop not found in this society', 404);
  const previous = {};
  for (const [field, value] of Object.entries(updates)) {
    previous[field] = shop[field] ?? null;
    shop[field] = value;
  }
  try {
    await shop.save();
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError(
        'A shop with this shopNumber already exists in this society',
        409
      );
    }
    throw error;
  }
  await audit({
    societyId,
    actorId,
    action: 'SHOP_UPDATED',
    entityType: 'Shop',
    entityId: shop._id,
    metadata: {
      updatedFields: Object.keys(updates),
      previous,
      updated: updates,
    },
  });
  return toShopDTO(shop);
};

const getMaintenanceConfig = async (societyId) => {
  const society = await Society.findById(societyId);
  if (!society) throw new AppError('Society not found', 404);
  return toMaintenanceConfigDTO(society);
};

const updateMaintenanceConfig = async ({ societyId, actorId, updates }) => {
  const society = await Society.findById(societyId);
  if (!society) throw new AppError('Society not found', 404);
  const previous = {};
  for (const [field, value] of Object.entries(updates)) {
    previous[field] = society.maintenanceConfig?.[field] ?? null;
    society.set(`maintenanceConfig.${field}`, value);
  }
  await society.save();
  await audit({
    societyId,
    actorId,
    action: 'FINANCIAL_CONFIG_UPDATED',
    entityType: 'Society',
    entityId: society._id,
    metadata: {
      updatedFields: Object.keys(updates),
      previous,
      updated: updates,
    },
  });
  return toMaintenanceConfigDTO(society);
};

const getShopMaintenanceConfig = async (societyId) => {
  const society = await Society.findById(societyId);
  if (!society) throw new AppError('Society not found', 404);
  return toShopMaintenanceConfigDTO(society);
};

const updateShopMaintenanceConfig = async ({ societyId, actorId, updates }) => {
  const society = await Society.findById(societyId);
  if (!society) throw new AppError('Society not found', 404);
  const previous = {};
  for (const [field, value] of Object.entries(updates)) {
    previous[field] = society.shopMaintenanceConfig?.[field] ?? null;
    society.set(`shopMaintenanceConfig.${field}`, value);
  }
  await society.save();
  await audit({
    societyId,
    actorId,
    action: 'SHOP_FINANCIAL_CONFIG_UPDATED',
    entityType: 'Society',
    entityId: society._id,
    metadata: {
      updatedFields: Object.keys(updates),
      previous,
      updated: updates,
    },
  });
  return toShopMaintenanceConfigDTO(society);
};

const calculateBillCharges = (flat, config) => {
  const area = Number(flat.areaSqFt);
  let maintenance;
  if (config.maintenanceMethod === 'fixed_per_flat') {
    maintenance = config.fixedMonthlyAmount;
  } else if (config.maintenanceMethod === 'by_bhk') {
    const bhkRate = (config.bhkRates || []).find(
      (entry) => entry.bhkType === String(flat.flatType || '').trim().toUpperCase()
    );
    maintenance = bhkRate?.amount;
  } else {
    throw new AppError(
      'Configure fixed_per_flat or by_bhk maintenance method before generating bills',
      409
    );
  }
  if (!Number.isFinite(maintenance) || maintenance <= 0) {
    throw new AppError(
      `Configure a positive maintenance amount for flat ${flat.wing}-${flat.flatNumber}`,
      409
    );
  }
  const hasParking = Boolean(flat.parkingNumber);
  const parking = hasParking ? config.parkingPerSlot || 0 : 0;
  const chargeBreakdown = {
    maintenance: roundCurrency(maintenance),
    water: 0,
    sinkingFund: 0,
    repairFund: 0,
    parking: roundCurrency(parking),
    other: 0,
  };
  const totalAmount = roundCurrency(
    chargeBreakdown.maintenance + chargeBreakdown.parking
  );
  if (totalAmount <= 0) {
    throw new AppError(
      `Flat ${flat.wing}-${flat.flatNumber} has no billable charges`,
      409
    );
  }
  return {
    chargeBreakdown,
    totalAmount,
    billingCalculationSnapshot: {
      areaSqFt: Number.isFinite(area) ? area : null,
      rates: {
        maintenanceMethod: config.maintenanceMethod,
        fixedMonthlyAmount:
          config.maintenanceMethod === 'fixed_per_flat'
            ? config.fixedMonthlyAmount
            : null,
        bhkRates:
          config.maintenanceMethod === 'by_bhk' ? config.bhkRates ?? [] : [],
        parkingPerSlot: parking,
        dueDay: config.dueDay ?? 10,
        interestRate: config.interestRate ?? null,
        gracePeriodDays: config.gracePeriodDays ?? null,
      },
    },
  };
};

const generateBills = async ({
  societyId,
  actorId,
  billingMonth,
  billingYear,
}) => {
  const cycleExists = await Bill.exists({
    society: societyId,
    billingMonth,
    billingYear,
    $or: [
      { unitType: 'flat' },
      { unitType: { $exists: false }, flat: { $type: 'objectId' } },
    ],
  });
  if (cycleExists) {
    throw new AppError('Bills already exist for this billing cycle', 409);
  }

  const [society, flats] = await Promise.all([
    Society.findById(societyId),
    Flat.find({ society: societyId }).sort({
      wing: 1,
      flatNumber: 1,
    }),
  ]);
  if (!society) throw new AppError('Society not found', 404);
  if (flats.length === 0) {
    throw new AppError('No flats are available for billing', 409);
  }

  const config = toMaintenanceConfigDTO(society);
  const dueDate = new Date(
    billingYear,
    billingMonth - 1,
    config.dueDay,
    23,
    59,
    59,
    999
  );
  const now = new Date();
  const billsToCreate = flats.map((flat) => {
    const calculation = calculateBillCharges(flat, config);
    const flatLabel = `${flat.wing}${flat.flatNumber}`.replace(/[^a-zA-Z0-9-]/g, '');
    return {
      society: societyId,
      unitType: 'flat',
      flat: flat._id,
      billingMonth,
      billingYear,
      billNumber: `BILL-${billingYear}${String(billingMonth).padStart(2, '0')}-${flatLabel}`,
      chargeBreakdown: calculation.chargeBreakdown,
      totalAmount: calculation.totalAmount,
      dueDate,
      billingCalculationSnapshot: {
        ...calculation.billingCalculationSnapshot,
        configVersion: 1,
        calculatedAt: now.toISOString(),
      },
      status: dueDate < now ? 'overdue' : 'unpaid',
    };
  });

  let bills;
  try {
    bills = await Bill.create(billsToCreate);
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError('Bills already exist for this billing cycle', 409);
    }
    throw error;
  }

  await AuditLog.insertMany(
    bills.map((bill) => ({
      society: societyId,
      actor: actorId,
      action: 'BILL_GENERATED',
      entityType: 'Bill',
      entityId: bill._id,
      metadata: {
        billingMonth,
        billingYear,
        unitType: 'flat',
        flatId: String(bill.flat),
        totalAmount: bill.totalAmount,
      },
    }))
  );
  return bills.map((bill) => toBillDTO(bill));
};

const generateShopBills = async ({
  societyId,
  actorId,
  billingMonth,
  billingYear,
}) => {
  const session = await mongoose.startSession();
  let bills;
  let shopById;
  try {
    await session.withTransaction(async () => {
      const cycleExists = await withSession(
        Bill.exists({
          society: societyId,
          billingMonth,
          billingYear,
          unitType: 'shop',
        }),
        session
      );
      if (cycleExists) {
        throw new AppError('Shop bills already exist for this billing cycle', 409);
      }

      const [society, shops] = await Promise.all([
        withSession(Society.findById(societyId), session),
        withSession(
          Shop.find({ society: societyId, isActive: true }).sort({ shopNumber: 1 }),
          session
        ),
      ]);
      if (!society) throw new AppError('Society not found', 404);
      if (shops.length === 0) {
        throw new AppError('No active shops are available for billing', 409);
      }

      const config = toShopMaintenanceConfigDTO(society);
      const fixedMonthlyAmount = Number(config.fixedMonthlyAmount);
      if (!Number.isFinite(fixedMonthlyAmount) || fixedMonthlyAmount <= 0) {
        throw new AppError(
          'Configure a positive fixedMonthlyAmount before generating shop bills',
          409
        );
      }

      const amount = roundCurrency(fixedMonthlyAmount);
      const dueDate = new Date(
        billingYear,
        billingMonth - 1,
        config.dueDay,
        23,
        59,
        59,
        999
      );
      const now = new Date();
      const usedLabels = new Set();
      shopById = new Map(shops.map((shop) => [String(shop._id), shop]));

      const billsToCreate = shops.map((shop, index) => {
        const rawLabel =
          String(shop.shopNumber || '').replace(/[^a-zA-Z0-9-]/g, '') ||
          String(shop._id).slice(-6);
        const label = usedLabels.has(rawLabel) ? `${rawLabel}-${index + 1}` : rawLabel;
        usedLabels.add(label);

        return {
          society: societyId,
          unitType: 'shop',
          shop: shop._id,
          billingMonth,
          billingYear,
          billNumber: `SBILL-${billingYear}${String(billingMonth).padStart(2, '0')}-${label}`,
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
              dueDay: config.dueDay,
              interestRate: config.interestRate,
              gracePeriodDays: config.gracePeriodDays,
              interestEnabled: false,
            },
            configVersion: 1,
            calculatedAt: now.toISOString(),
          },
          status: dueDate < now ? 'overdue' : 'unpaid',
        };
      });

      const createdBills = await Bill.create(billsToCreate, {
        session,
        ordered: true,
      });
      bills = Array.isArray(createdBills) ? createdBills : [createdBills];

      await AuditLog.insertMany(
        bills.map((bill) => ({
          society: societyId,
          actor: actorId,
          action: 'SHOP_BILL_GENERATED',
          entityType: 'Bill',
          entityId: bill._id,
          metadata: {
            billingMonth,
            billingYear,
            unitType: 'shop',
            shopId: String(bill.shop),
            totalAmount: bill.totalAmount,
          },
        })),
        { session, ordered: true }
      );
    });
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError('Shop bills already exist for this billing cycle', 409);
    }
    throw error;
  } finally {
    await session.endSession();
  }

  return bills.map((bill) =>
    toBillDTO(bill, null, shopById.get(String(bill.shop)) || null)
  );
};

const buildPagination = (page, limit, total) => ({
  page,
  limit,
  total,
  pages: Math.ceil(total / limit),
});

const listBills = async ({ societyId, membership, filters }) => {
  const { query, unitOr } = buildUnitScopedQuery({
    societyId,
    membership,
    filters,
  });
  let statusOr = null;
  if (filters.status === 'overdue') {
    statusOr = [
      { status: 'overdue' },
      { status: 'unpaid', dueDate: { $lt: new Date() } },
    ];
  } else if (filters.status === 'unpaid') {
    query.status = 'unpaid';
    query.dueDate = { $gte: new Date() };
  } else if (filters.status) {
    query.status = filters.status;
  }

  if (unitOr && statusOr) {
    query.$and = [{ $or: unitOr }, { $or: statusOr }];
  } else if (unitOr) {
    query.$or = unitOr;
  } else if (statusOr) {
    query.$or = statusOr;
  }

  const [bills, total] = await Promise.all([
    Bill.find(query)
      .populate('flat')
      .populate('shop')
      .sort({ billingYear: -1, billingMonth: -1, createdAt: -1 })
      .skip((filters.page - 1) * filters.limit)
      .limit(filters.limit),
    Bill.countDocuments(query),
  ]);
  return {
    bills: bills.map((bill) => toBillDTO(bill, bill.flat, bill.shop)),
    pagination: buildPagination(filters.page, filters.limit, total),
  };
};

const getBill = async ({ societyId, billId, membership }) => {
  const bill = await Bill.findOne({ _id: billId, society: societyId })
    .populate('flat')
    .populate('shop');
  if (!bill || !hasUnitAccess(bill, membership)) {
    throw new AppError('Bill not found in this society', 404);
  }
  return toBillDTO(bill, bill.flat, bill.shop);
};

const listPayments = async ({ societyId, membership, filters }) => {
  const { query, unitOr } = buildUnitScopedQuery({
    societyId,
    membership,
    filters,
  });
  if (unitOr) query.$or = unitOr;
  if (filters.billId) query.bill = filters.billId;
  if (filters.status) query.status = filters.status;

  const [payments, total] = await Promise.all([
    Payment.find(query)
      .populate('flat', 'wing flatNumber')
      .populate('shop', 'shopNumber shopName')
      .populate('bill', 'billNumber billingMonth billingYear unitType')
      .sort({ createdAt: -1 })
      .skip((filters.page - 1) * filters.limit)
      .limit(filters.limit),
    Payment.countDocuments(query),
  ]);
  return {
    payments: payments.map(toPaymentDTO),
    pagination: buildPagination(filters.page, filters.limit, total),
  };
};

const issuePaymentReceipts = async ({
  session,
  societyId,
  bill,
  payment,
  paymentDate,
  actorId,
  source,
}) => {
  const parkingAmount = roundCurrency(bill.chargeBreakdown.parking || 0);
  const maintenanceAmount = roundCurrency(bill.totalAmount - parkingAmount);
  const receiptTypes = [];
  if (maintenanceAmount > 0) {
    receiptTypes.push({
      chargeType: 'maintenance',
      amountReceived: maintenanceAmount,
    });
  }
  if (parkingAmount > 0) {
    receiptTypes.push({
      chargeType: 'parking',
      amountReceived: parkingAmount,
    });
  }
  const unitFields =
    bill.unitType === 'shop' || bill.shop
      ? { unitType: 'shop', shop: bill.shop }
      : { unitType: 'flat', flat: bill.flat };
  const receiptDocs = receiptTypes.map(({ chargeType, amountReceived }) => ({
    society: societyId,
    ...unitFields,
    bill: bill._id,
    payment: payment._id,
    chargeType,
    receiptNumber: `RCT-${bill.billNumber}-${chargeType === 'parking' ? 'P' : 'M'}`,
    amountReceived,
    paymentDate,
    issuedAt: paymentDate,
  }));
  const receipts = receiptDocs.length
    ? await Receipt.create(receiptDocs, { session, ordered: true })
    : [];
  return { receipts, source };
};

const completePaymentInTransaction = async ({
  session,
  societyId,
  paymentId,
  actorId,
  source,
  gatewayPayment = null,
}) => {
  const payment = await Payment.findOne({
    _id: paymentId,
    society: societyId,
    paymentMethod: gatewayPayment ? 'online' : 'offline',
  }).session(session);
  if (!payment) {
    throw new AppError('Payment not found in this society', 404);
  }

  if (payment.status === 'completed') {
    const receipts = await Receipt.find({ payment: payment._id }).session(session);
    return { payment: toPaymentDTO(payment), receipts: receipts.map(toReceiptDTO) };
  }
  if (payment.status !== (gatewayPayment ? 'initiated' : 'pending_verification')) {
    throw new AppError('This payment is not eligible for completion', 409);
  }

  const bill = await Bill.findOne({
    _id: payment.bill,
    society: societyId,
    ...(payment.shop ? { shop: payment.shop } : { flat: payment.flat }),
  }).session(session);
  if (!bill) throw new AppError('Bill linked to payment was not found', 409);
  if (bill.status === 'paid') {
    throw new AppError('Bill already has a completed payment', 409);
  }

  const completedAt = new Date();
  if (gatewayPayment) {
    const duplicateGatewayPayment = await Payment.findOne({
      gatewayPaymentId: gatewayPayment.id,
      _id: { $ne: payment._id },
    }).session(session);
    if (duplicateGatewayPayment) {
      throw new AppError('This Razorpay payment is already linked to another payment', 409);
    }
    payment.status = 'completed';
    payment.gatewayPaymentId = gatewayPayment.id;
    payment.gatewayCurrency = gatewayPayment.currency;
    payment.gatewayAmount = gatewayPayment.amount;
    payment.gatewayStatus = gatewayPayment.status;
    payment.gatewayOrderState = 'created';
    payment.$locals.allowGatewayUpdate = true;
  } else {
    payment.status = 'completed';
    payment.verification.verifiedBy = actorId;
    payment.verification.verificationDate = completedAt;
  }
  await payment.save({ session });

  bill.status = 'paid';
  await bill.save({ session });

  const { receipts } = await issuePaymentReceipts({
    session,
    societyId,
    bill,
    payment,
    paymentDate: completedAt,
    actorId,
    source,
  });
  const auditEntries = [
    {
      society: societyId,
      actor: actorId || payment.payer,
      action: gatewayPayment ? 'PAYMENT_COMPLETED' : 'PAYMENT_VERIFIED',
      entityType: 'Payment',
      entityId: payment._id,
      metadata: {
        billId: String(bill._id),
        unitType: bill.unitType || (bill.shop ? 'shop' : 'flat'),
        ...(bill.shop ? { shopId: String(bill.shop) } : {}),
        amount: payment.amount,
        source,
      },
    },
    {
      society: societyId,
      actor: actorId || payment.payer,
      action: 'BILL_MARKED_PAID',
      entityType: 'Bill',
      entityId: bill._id,
      metadata: {
        paymentId: String(payment._id),
        unitType: bill.unitType || (bill.shop ? 'shop' : 'flat'),
        source,
      },
    },
    ...receipts.map((receipt) => ({
      society: societyId,
      actor: actorId || payment.payer,
      action: 'RECEIPT_ISSUED',
      entityType: 'Receipt',
      entityId: receipt._id,
      metadata: {
        billId: String(bill._id),
        paymentId: String(payment._id),
        unitType: receipt.unitType || (receipt.shop ? 'shop' : 'flat'),
        chargeType: receipt.chargeType,
        amountReceived: receipt.amountReceived,
        source,
      },
    })),
  ];
  await AuditLog.create(auditEntries, { session, ordered: true });
  return {
    payment: toPaymentDTO(payment),
    receipts: receipts.map(toReceiptDTO),
  };
};

const submitOfflinePayment = async ({
  societyId,
  billId,
  userId,
  membership,
  offlineMode,
  transactionReference,
}) => {
  const bill = await Bill.findOne({ _id: billId, society: societyId });
  if (!bill || !hasUnitAccess(bill, membership)) {
    throw new AppError('Bill not found in this society', 404);
  }
  if (bill.status === 'paid') {
    throw new AppError('This bill has already been paid', 409);
  }
  const [pendingPayment, completedPayment, activeOnlinePayment] = await Promise.all([
    Payment.exists({
      bill: bill._id,
      society: societyId,
      paymentMethod: 'offline',
      status: 'pending_verification',
    }),
    Payment.exists({
      bill: bill._id,
      society: societyId,
      status: 'completed',
    }),
    Payment.exists({
      bill: bill._id,
      society: societyId,
      paymentMethod: 'online',
      status: 'initiated',
    }),
  ]);
  if (pendingPayment) {
    throw new AppError('A payment is already awaiting verification for this bill', 409);
  }
  if (completedPayment) {
    throw new AppError('This bill already has a completed payment', 409);
  }
  if (activeOnlinePayment) {
    throw new AppError('An online payment is already in progress for this bill', 409);
  }

  const unitFields =
    bill.unitType === 'shop' || bill.shop
      ? { unitType: 'shop', shop: bill.shop }
      : { unitType: 'flat', flat: bill.flat };

  let payment;
  try {
    payment = await Payment.create({
      society: societyId,
      ...unitFields,
      bill: bill._id,
      payer: userId,
      paymentMethod: 'offline',
      offlineMode,
      transactionReference,
      amount: bill.totalAmount,
      status: 'pending_verification',
    });
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError(
        'An active payment already uses this transaction reference',
        409
      );
    }
    throw error;
  }
  if (bill.dueDate < new Date() && bill.status === 'unpaid') {
    bill.status = 'overdue';
    await bill.save();
  }
  await audit({
    societyId,
    actorId: userId,
    action: 'PAYMENT_OFFLINE_SUBMITTED',
    entityType: 'Payment',
    entityId: payment._id,
    metadata: {
      billId: String(bill._id),
      unitType: unitFields.unitType,
      ...(unitFields.shop ? { shopId: String(unitFields.shop) } : {}),
      amount: payment.amount,
      offlineMode,
    },
  });
  return toPaymentDTO(payment);
};

const verifyOfflinePayment = async ({
  societyId,
  paymentId,
  actorId,
  decision,
  rejectionReason,
}) => {
  if (!mongoose.Types.ObjectId.isValid(paymentId)) {
    throw new AppError('Invalid paymentId format', 400);
  }

  const session = await mongoose.startSession();
  let result;
  try {
    await session.withTransaction(async () => {
      const payment = await Payment.findOne({
        _id: paymentId,
        society: societyId,
        paymentMethod: 'offline',
      }).session(session);
      if (!payment) {
        throw new AppError('Offline payment not found in this society', 404);
      }
      if (payment.status !== 'pending_verification') {
        throw new AppError('Only pending offline payments can be verified', 409);
      }
      if (String(payment.payer) === String(actorId)) {
        throw new AppError('Treasurers cannot verify their own payments', 403);
      }

      if (decision === 'reject') {
        payment.status = 'rejected';
        payment.verification.rejectionReason = rejectionReason;
        await payment.save({ session });
        await AuditLog.create(
          [{
            society: societyId,
            actor: actorId,
            action: 'PAYMENT_REJECTED',
            entityType: 'Payment',
            entityId: payment._id,
            metadata: { rejectionReason },
          }],
          { session }
        );
        result = { payment: toPaymentDTO(payment), receipts: [] };
        return;
      }

      result = await completePaymentInTransaction({
        session,
        societyId,
        paymentId: payment._id,
        actorId,
        source: 'offline_treasurer_approval',
      });
    });
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError('The payment or its receipts have already been issued', 409);
    }
    throw error;
  } finally {
    await session.endSession();
  }
  return result;
};

const buildRazorpayOrderResponse = (payment, { reused = false } = {}) => {
  const { keyId } = getRazorpayConfig();
  return {
    paymentId: String(payment._id),
    orderId: payment.gatewayOrderId,
    amount: toPaise(payment.amount),
    currency: payment.gatewayCurrency || 'INR',
    keyId,
    status: payment.status,
    reused,
  };
};

const saveGatewayState = async (payment, updates) => {
  Object.assign(payment, updates);
  if (updates.gatewayOrderId !== undefined || updates.gatewayPaymentId !== undefined) {
    payment.$locals.allowGatewayUpdate = true;
  }
  await payment.save();
  return payment;
};

const reconcileOnlineAttempt = async ({ payment, actorId = null }) => {
  if (!payment.gatewayOrderId) {
    throw new AppError(
      'This payment order has an uncertain gateway outcome. Retry after reconciliation.',
      409
    );
  }

  let order;
  try {
    order = await RazorpayGateway.fetchOrder(payment.gatewayOrderId);
  } catch (error) {
    throw gatewayUnavailable(error);
  }

  const expectedAmount = toPaise(payment.amount);
  if (Number(order.amount) !== expectedAmount || order.currency !== 'INR') {
    await saveGatewayState(payment, {
      gatewayOrderState: 'uncertain',
      gatewayStatus: 'uncertain',
    });
    throw new AppError('The Razorpay order does not match the bill amount or currency', 409);
  }

  let gatewayPayments;
  try {
    gatewayPayments = await RazorpayGateway.fetchOrderPayments(payment.gatewayOrderId);
  } catch (error) {
    throw gatewayUnavailable(error);
  }
  const payments = Array.isArray(gatewayPayments?.items) ? gatewayPayments.items : [];
  const captured = payments.find(
    (candidate) =>
      candidate.order_id === payment.gatewayOrderId &&
      candidate.status === 'captured'
  );
  if (captured) {
    return completeOnlinePayment({
      societyId: String(payment.society),
      paymentId: payment._id,
      actorId: actorId || payment.payer,
      gatewayPayment: captured,
      source: 'razorpay_reconciliation',
    });
  }

  const failed = payments.find((candidate) => candidate.status === 'failed');
  await saveGatewayState(payment, {
    gatewayOrderState: ['created', 'attempted'].includes(order.status)
      ? 'created'
      : failed
      ? 'failed'
      : 'uncertain',
    gatewayStatus: failed?.status || order.status || 'uncertain',
    status: failed ? 'failed' : payment.status,
  });
  return {
    completed: false,
    order: buildRazorpayOrderResponse(payment, { reused: true }),
  };
};

const createRazorpayOrder = async ({ societyId, billId, userId, membership }) => {
  const { flatId, shopIds } = assertResidentPaymentRole(membership);
  const billFilter = { _id: billId, society: societyId };
  if (membership.role === RESIDENT_ROLE && shopIds.length === 0) {
    billFilter.flat = flatId;
  } else if (membership.role === RESIDENT_ROLE) {
    billFilter.$or = [{ flat: flatId }, { shop: { $in: shopIds } }];
  } else {
    billFilter.shop = shopIds.length === 1 ? shopIds[0] : { $in: shopIds };
  }
  const bill = await Bill.findOne(billFilter);
  if (!bill || !hasUnitAccess(bill, membership)) {
    throw new AppError('Bill not found in this society', 404);
  }
  if (bill.status === 'paid') {
    throw new AppError('This bill has already been paid', 409);
  }

  const unitFilter =
    bill.unitType === 'shop' || bill.shop
      ? { shop: bill.shop }
      : { flat: bill.flat };
  const unitFields =
    bill.unitType === 'shop' || bill.shop
      ? { unitType: 'shop', shop: bill.shop }
      : { unitType: 'flat', flat: bill.flat };

  const amount = Number(bill.totalAmount);
  const amountPaise = toPaise(amount);
  const [pendingOfflinePayment, completedPayment] = await Promise.all([
    Payment.exists({
      bill: bill._id,
      society: societyId,
      paymentMethod: 'offline',
      status: 'pending_verification',
    }),
    Payment.exists({ bill: bill._id, society: societyId, status: 'completed' }),
  ]);
  if (pendingOfflinePayment) {
    throw new AppError('An offline payment is already awaiting verification for this bill', 409);
  }
  if (completedPayment) {
    throw new AppError('This bill already has a completed payment', 409);
  }
  let payment = await Payment.findOne({
    society: societyId,
    ...unitFilter,
    bill: bill._id,
    payer: userId,
    paymentMethod: 'online',
    status: 'initiated',
  });

  if (payment) {
    if (payment.gatewayOrderId && payment.gatewayOrderState !== 'uncertain') {
      return buildRazorpayOrderResponse(payment, { reused: true });
    }
    if (payment.gatewayOrderId && payment.gatewayOrderState === 'uncertain') {
      const reconciled = await reconcileOnlineAttempt({ payment, actorId: userId });
      if (reconciled.completed === false) return reconciled.order;
      return buildRazorpayOrderResponse(reconciled.payment, { reused: true });
    }
    throw new AppError(
      'Payment order creation is already in progress. Retry shortly without creating another payment.',
      409
    );
  }

  try {
    payment = await Payment.create({
      society: societyId,
      ...unitFields,
      bill: bill._id,
      payer: userId,
      paymentMethod: 'online',
      amount,
      gatewayCurrency: 'INR',
      gatewayAmount: amountPaise,
      gatewayOrderState: 'creating',
      status: 'initiated',
    });
  } catch (error) {
    if (error.code === 11000) {
      payment = await Payment.findOne({
        society: societyId,
        ...unitFilter,
        bill: bill._id,
        paymentMethod: 'online',
        status: 'initiated',
      });
      if (payment?.gatewayOrderId) {
        return buildRazorpayOrderResponse(payment, { reused: true });
      }
      throw new AppError(
        'Another payment order is being created for this bill. Retry shortly.',
        409
      );
    }
    throw error;
  }

  let gatewayOrder;
  try {
    gatewayOrder = await RazorpayGateway.createOrder({
      amount: amountPaise,
      receipt: `SE-${String(payment._id)}`,
      notes: {
        society_id: String(societyId),
        bill_id: String(bill._id),
        payment_id: String(payment._id),
        unit_type: unitFields.unitType,
      },
    });
  } catch (error) {
    await saveGatewayState(payment, {
      gatewayOrderState: 'uncertain',
      gatewayStatus: 'uncertain',
    }).catch(() => {});
    throw gatewayUnavailable(error);
  }

  if (
    !gatewayOrder?.id ||
    Number(gatewayOrder.amount) !== amountPaise ||
    gatewayOrder.currency !== 'INR'
  ) {
    await saveGatewayState(payment, {
      gatewayOrderState: 'uncertain',
      gatewayStatus: 'uncertain',
    }).catch(() => {});
    throw new AppError('Razorpay returned an invalid order response', 502);
  }

  try {
    await saveGatewayState(payment, {
      gatewayOrderId: gatewayOrder.id,
      gatewayCurrency: gatewayOrder.currency,
      gatewayAmount: gatewayOrder.amount,
      gatewayStatus: gatewayOrder.status || 'created',
      gatewayOrderState: 'created',
    });
  } catch (error) {
    await saveGatewayState(payment, {
      gatewayOrderState: 'uncertain',
      gatewayStatus: 'uncertain',
    }).catch(() => {});
    throw gatewayUnavailable(error);
  }
  return buildRazorpayOrderResponse(payment);
};

const completeOnlinePayment = async ({
  societyId,
  paymentId,
  actorId,
  gatewayPayment,
  source,
}) => {
  const session = await mongoose.startSession();
  let result;
  try {
    await session.withTransaction(async () => {
      result = await completePaymentInTransaction({
        session,
        societyId,
        paymentId,
        actorId,
        source,
        gatewayPayment,
      });
    });
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError('This online payment has already been completed', 409);
    }
    throw error;
  } finally {
    await session.endSession();
  }
  return result;
};

const verifyRazorpayPayment = async ({
  societyId,
  userId,
  membership,
  orderId,
  paymentId,
  signature,
}) => {
  const { flatId, shopIds } = assertResidentPaymentRole(membership);
  const paymentFilter = {
    society: societyId,
    payer: userId,
    paymentMethod: 'online',
    gatewayOrderId: orderId,
  };
  if (membership.role === RESIDENT_ROLE && shopIds.length === 0) {
    paymentFilter.flat = flatId;
  } else if (membership.role === RESIDENT_ROLE) {
    paymentFilter.$or = [{ flat: flatId }, { shop: { $in: shopIds } }];
  } else {
    paymentFilter.shop = shopIds.length === 1 ? shopIds[0] : { $in: shopIds };
  }
  const payment = await Payment.findOne(paymentFilter);
  if (!payment || !hasUnitAccess(payment, membership)) {
    throw new AppError('Online payment order was not found', 404);
  }

  if (payment.status === 'completed') {
    if (payment.gatewayPaymentId !== paymentId) {
      throw new AppError('This payment order was completed with another payment ID', 409);
    }
    const receipts = await Receipt.find({ payment: payment._id });
    return { payment: toPaymentDTO(payment), receipts: receipts.map(toReceiptDTO) };
  }
  if (payment.status !== 'initiated') {
    throw new AppError('This online payment is no longer active', 409);
  }

  if (!RazorpayGateway.verifyCheckoutSignature({ orderId: payment.gatewayOrderId, paymentId, signature })) {
    throw new AppError('Razorpay payment signature is invalid', 400);
  }

  let gatewayOrder;
  let gatewayPayment;
  try {
    [gatewayOrder, gatewayPayment] = await Promise.all([
      RazorpayGateway.fetchOrder(payment.gatewayOrderId),
      RazorpayGateway.fetchPayment(paymentId),
    ]);
  } catch (error) {
    throw gatewayUnavailable(error);
  }

  const expectedAmount = toPaise(payment.amount);
  if (
    gatewayOrder?.id !== payment.gatewayOrderId ||
    gatewayPayment?.order_id !== payment.gatewayOrderId ||
    Number(gatewayOrder?.amount) !== expectedAmount ||
    Number(gatewayPayment?.amount) !== expectedAmount ||
    gatewayOrder?.currency !== 'INR' ||
    gatewayPayment?.currency !== 'INR'
  ) {
    throw new AppError('Razorpay payment details do not match the bill', 409);
  }
  if (gatewayPayment.id !== paymentId) {
    throw new AppError('Razorpay payment ID does not match the fetched payment', 409);
  }
  if (gatewayPayment.status !== 'captured') {
    await saveGatewayState(payment, {
      gatewayStatus: gatewayPayment.status || 'uncertain',
      gatewayOrderState: 'uncertain',
    });
    throw new AppError('Razorpay payment has not been captured yet', 409);
  }

  return completeOnlinePayment({
    societyId,
    paymentId: payment._id,
    actorId: userId,
    gatewayPayment,
    source: 'razorpay_checkout_verification',
  });
};

const processRazorpayWebhook = async ({ eventType, payload }) => {
  const paymentEntity = payload?.payment?.entity;
  const orderEntity = payload?.order?.entity;
  const orderId = paymentEntity?.order_id || orderEntity?.id;
  if (!orderId) return { ignored: true };

  const localPayment = await Payment.findOne({
    gatewayOrderId: orderId,
    paymentMethod: 'online',
  });
  if (!localPayment) return { ignored: true };
  if (localPayment.status === 'completed') return { completed: true };

  if (eventType === 'payment.failed') {
    await saveGatewayState(localPayment, {
      gatewayPaymentId: paymentEntity?.id || undefined,
      gatewayStatus: 'failed',
      gatewayOrderState: 'failed',
      status: 'failed',
    });
    return { failed: true };
  }

  if (eventType === 'payment.authorized') {
    await saveGatewayState(localPayment, {
      gatewayPaymentId: paymentEntity?.id || undefined,
      gatewayStatus: 'authorized',
    });
    return { authorized: true };
  }

  if (!['payment.captured', 'order.paid'].includes(eventType)) {
    return { ignored: true };
  }

  let gatewayPayment = paymentEntity;
  try {
    const gatewayOrder = await RazorpayGateway.fetchOrder(orderId);
    if (!gatewayPayment?.id) {
      const payments = await RazorpayGateway.fetchOrderPayments(orderId);
      gatewayPayment = (payments?.items || []).find(
        (candidate) => candidate.order_id === orderId && candidate.status === 'captured'
      );
    } else {
      gatewayPayment = await RazorpayGateway.fetchPayment(gatewayPayment.id);
    }
    if (
      !gatewayPayment ||
      !['attempted', 'paid'].includes(gatewayOrder.status) ||
      gatewayPayment.status !== 'captured'
    ) {
      return { pending: true };
    }
    const expectedAmount = toPaise(localPayment.amount);
    if (
      gatewayOrder.id !== orderId ||
      gatewayPayment.order_id !== orderId ||
      Number(gatewayOrder.amount) !== expectedAmount ||
      Number(gatewayPayment.amount) !== expectedAmount ||
      gatewayOrder.currency !== 'INR' ||
      gatewayPayment.currency !== 'INR'
    ) {
      throw new AppError('Razorpay webhook payment details do not match the bill', 409);
    }
  } catch (error) {
    if (error instanceof AppError && error.statusCode === 409) throw error;
    throw gatewayUnavailable(error);
  }

  return completeOnlinePayment({
    societyId: String(localPayment.society),
    paymentId: localPayment._id,
    actorId: localPayment.payer,
    gatewayPayment,
    source: `razorpay_webhook:${eventType}`,
  });
};

const isWebhookProcessingStale = (event, staleCutoff) => {
  if (!event || event.status !== 'processing') return false;
  const startedAt = event.processingStartedAt || event.updatedAt || event.createdAt;
  if (!startedAt) return false;
  const startedDate = startedAt instanceof Date ? startedAt : new Date(startedAt);
  if (Number.isNaN(startedDate.getTime())) return false;
  return startedDate.getTime() <= staleCutoff.getTime();
};

const claimWebhookEvent = async ({
  eventId,
  eventType,
  gatewayOrderId,
  gatewayPaymentId,
  payloadHash,
  staleAfterMs = process.env.WEBHOOK_PROCESSING_TIMEOUT_MS,
}) => {
  const now = new Date();
  const processingToken = crypto.randomUUID();
  const timeoutMs = parseWebhookStaleTimeoutMs(staleAfterMs);
  const staleCutoff = new Date(now.getTime() - timeoutMs);

  try {
    return {
      event: await PaymentWebhookEvent.create({
        provider: 'razorpay',
        eventId,
        eventType,
        gatewayOrderId,
        gatewayPaymentId,
        payloadHash,
        status: 'processing',
        processingStartedAt: now,
        processingToken,
        attemptCount: 1,
      }),
      duplicate: false,
      reclaimed: false,
      inFlight: false,
      processingToken,
    };
  } catch (error) {
    if (error.code !== 11000) throw error;
    const existing = await PaymentWebhookEvent.findOne({ provider: 'razorpay', eventId });
    if (!existing) {
      return {
        event: null,
        duplicate: false,
        reclaimed: false,
        inFlight: false,
        processingToken: null,
      };
    }
    if (existing.payloadHash && payloadHash && existing.payloadHash !== payloadHash) {
      throw new AppError('Razorpay webhook payload does not match existing event', 409);
    }
    if (existing.status === 'completed') {
      return {
        event: existing,
        duplicate: true,
        reclaimed: false,
        inFlight: false,
        processingToken: null,
      };
    }

    const canReclaim =
      existing.status === 'failed' || isWebhookProcessingStale(existing, staleCutoff);
    if (!canReclaim) {
      return {
        event: existing,
        duplicate: true,
        reclaimed: false,
        inFlight: true,
        processingToken: null,
      };
    }

    const legacyCutoffFilter = [
      { updatedAt: { $lte: staleCutoff } },
      { updatedAt: null, createdAt: { $lte: staleCutoff } },
      { updatedAt: { $exists: false }, createdAt: { $lte: staleCutoff } },
    ];
    const reclaimed = await PaymentWebhookEvent.findOneAndUpdate(
      {
        _id: existing._id,
        provider: 'razorpay',
        eventId,
        $or: [
          { status: 'failed' },
          {
            status: 'processing',
            processingStartedAt: { $lte: staleCutoff },
          },
          {
            status: 'processing',
            processingStartedAt: null,
            $or: legacyCutoffFilter,
          },
          {
            status: 'processing',
            processingStartedAt: { $exists: false },
            $or: legacyCutoffFilter,
          },
        ],
      },
      {
        $set: {
          status: 'processing',
          failureMessage: null,
          processingStartedAt: now,
          processingToken,
          eventType,
          gatewayOrderId: gatewayOrderId || existing.gatewayOrderId || null,
          gatewayPaymentId: gatewayPaymentId || existing.gatewayPaymentId || null,
          ...(payloadHash && !existing.payloadHash ? { payloadHash } : {}),
        },
        $inc: { attemptCount: 1 },
      },
      { new: true }
    );

    if (reclaimed) {
      return {
        event: reclaimed,
        duplicate: true,
        reclaimed: true,
        inFlight: false,
        processingToken,
      };
    }

    const latest = await PaymentWebhookEvent.findOne({ provider: 'razorpay', eventId });
    if (latest?.status === 'completed') {
      return {
        event: latest,
        duplicate: true,
        reclaimed: false,
        inFlight: false,
        processingToken: null,
      };
    }
    return {
      event: latest || existing,
      duplicate: true,
      reclaimed: false,
      inFlight: true,
      processingToken: null,
    };
  }
};

const markWebhookEvent = async ({
  eventId,
  status,
  failureMessage = null,
  processingToken = null,
}) =>
  PaymentWebhookEvent.updateOne(
    {
      provider: 'razorpay',
      eventId,
      ...(processingToken ? { processingToken } : {}),
    },
    {
      $set: {
        status,
        failureMessage,
        processedAt: status === 'completed' ? new Date() : null,
        processingToken: null,
      },
    }
  );

const populateQueryIfSupported = (query, path, select) =>
  typeof query?.populate === 'function' ? query.populate(path, select) : query;

const listReceipts = async ({ societyId, membership, filters }) => {
  const { query, unitOr } = buildUnitScopedQuery({
    societyId,
    membership,
    filters,
  });
  if (unitOr) query.$or = unitOr;
  if (filters.chargeType) query.chargeType = filters.chargeType;

  let receiptQuery = Receipt.find(query)
    .sort({ issuedAt: -1 })
    .skip((filters.page - 1) * filters.limit)
    .limit(filters.limit);
  receiptQuery = populateQueryIfSupported(receiptQuery, 'flat', 'wing flatNumber');
  receiptQuery = populateQueryIfSupported(receiptQuery, 'shop', 'shopNumber shopName');
  receiptQuery = populateQueryIfSupported(
    receiptQuery,
    'bill',
    'billNumber billingMonth billingYear'
  );

  const [receipts, total] = await Promise.all([
    receiptQuery,
    Receipt.countDocuments(query),
  ]);
  return {
    receipts: receipts.map(toReceiptDTO),
    pagination: buildPagination(filters.page, filters.limit, total),
  };
};

const getReceipt = async ({ societyId, receiptId, membership }) => {
  if (!mongoose.Types.ObjectId.isValid(receiptId)) {
    throw new AppError('Invalid receiptId format', 400);
  }
  const receipt = await Receipt.findOne({ _id: receiptId, society: societyId });
  if (!receipt || !hasUnitAccess(receipt, membership)) {
    throw new AppError('Receipt not found in this society', 404);
  }
  if (typeof receipt.populate === 'function') {
    await receipt.populate([
      { path: 'flat', select: 'wing flatNumber' },
      { path: 'shop', select: 'shopNumber shopName' },
      { path: 'bill', select: 'billNumber billingMonth billingYear' },
    ]);
  }
  return toReceiptDTO(receipt);
};

const dashboardOverdueExpression = (now) => ({
  $or: [
    { $eq: ['$status', 'overdue'] },
    {
      $and: [
        { $eq: ['$status', 'unpaid'] },
        { $lt: ['$dueDate', now] },
      ],
    },
  ],
});

const billTotalsFacetStages = (overdue) => [
  {
    $group: {
      _id: null,
      count: { $sum: 1 },
      billedAmount: { $sum: '$totalAmount' },
      outstandingAmount: {
        $sum: {
          $cond: [{ $eq: ['$status', 'paid'] }, 0, '$totalAmount'],
        },
      },
      overdueCount: { $sum: { $cond: [overdue, 1, 0] } },
      overdueAmount: {
        $sum: { $cond: [overdue, '$totalAmount', 0] },
      },
    },
  },
];

const dashboardBillPipeline = ({ societyId, flatId, now }) => {
  const match = { society: societyId, ...(flatId ? { flat: flatId } : {}) };
  const overdue = dashboardOverdueExpression(now);
  const flatMatch = {
    $or: [
      { unitType: 'flat' },
      { unitType: { $exists: false }, flat: { $type: 'objectId' } },
    ],
  };
  return [
    { $match: match },
    {
      $facet: {
        totals: billTotalsFacetStages(overdue),
        residentialTotals: [{ $match: flatMatch }, ...billTotalsFacetStages(overdue)],
        shopTotals: [{ $match: { unitType: 'shop' } }, ...billTotalsFacetStages(overdue)],
        nextDueDate: [
          { $match: { status: 'unpaid', dueDate: { $gte: now } } },
          { $sort: { dueDate: 1 } },
          { $limit: 1 },
          { $project: { _id: 0, dueDate: 1 } },
        ],
        residentialNextDueDate: [
          { $match: { ...flatMatch, status: 'unpaid', dueDate: { $gte: now } } },
          { $sort: { dueDate: 1 } },
          { $limit: 1 },
          { $project: { _id: 0, dueDate: 1 } },
        ],
        shopNextDueDate: [
          { $match: { unitType: 'shop', status: 'unpaid', dueDate: { $gte: now } } },
          { $sort: { dueDate: 1 } },
          { $limit: 1 },
          { $project: { _id: 0, dueDate: 1 } },
        ],
        flatCompliance: [
          { $match: { flat: { $exists: true, $ne: null } } },
          {
            $group: {
              _id: '$flat',
              outstandingBills: {
                $sum: { $cond: [{ $eq: ['$status', 'paid'] }, 0, 1] },
              },
              overdueBills: { $sum: { $cond: [overdue, 1, 0] } },
            },
          },
          {
            $group: {
              _id: null,
              billedFlats: { $sum: 1 },
              fullyPaidFlats: {
                $sum: { $cond: [{ $eq: ['$outstandingBills', 0] }, 1, 0] },
              },
              flatsWithOutstanding: {
                $sum: { $cond: [{ $gt: ['$outstandingBills', 0] }, 1, 0] },
              },
              overdueFlats: {
                $sum: { $cond: [{ $gt: ['$overdueBills', 0] }, 1, 0] },
              },
            },
          },
        ],
        shopCompliance: [
          { $match: { shop: { $exists: true, $ne: null } } },
          {
            $group: {
              _id: '$shop',
              outstandingBills: {
                $sum: { $cond: [{ $eq: ['$status', 'paid'] }, 0, 1] },
              },
              overdueBills: { $sum: { $cond: [overdue, 1, 0] } },
            },
          },
          {
            $group: {
              _id: null,
              billedShops: { $sum: 1 },
              fullyPaidShops: {
                $sum: { $cond: [{ $eq: ['$outstandingBills', 0] }, 1, 0] },
              },
              shopsWithOutstanding: {
                $sum: { $cond: [{ $gt: ['$outstandingBills', 0] }, 1, 0] },
              },
              overdueShops: {
                $sum: { $cond: [{ $gt: ['$overdueBills', 0] }, 1, 0] },
              },
            },
          },
        ],
      },
    },
  ];
};

const effectiveUnitTypeExpr = (prefix = '$') => ({
  $ifNull: [
    `${prefix}unitType`,
    {
      $cond: [
        { $ne: [{ $ifNull: [`${prefix}shop`, null] }, null] },
        'shop',
        'flat',
      ],
    },
  ],
});

const dashboardPaymentPipeline = ({ societyId, flatId, payerId }) => [
  {
    $match: {
      society: societyId,
      ...(flatId ? { flat: flatId } : {}),
      status: { $in: ['completed', 'pending_verification'] },
      ...(payerId
        ? {
            $or: [
              { status: 'completed' },
              { status: 'pending_verification', payer: payerId },
            ],
          }
        : {}),
    },
  },
  {
    $lookup: {
      from: Bill.collection.name,
      let: {
        paymentBill: '$bill',
        paymentSociety: '$society',
        paymentFlat: '$flat',
        paymentShop: '$shop',
        paymentUnitType: effectiveUnitTypeExpr('$'),
      },
      pipeline: [
        {
          $match: {
            $expr: {
              $and: [
                { $eq: ['$_id', '$$paymentBill'] },
                { $eq: ['$society', '$$paymentSociety'] },
                { $eq: [effectiveUnitTypeExpr('$'), '$$paymentUnitType'] },
                {
                  $or: [
                    {
                      $and: [
                        { $eq: ['$$paymentUnitType', 'flat'] },
                        { $ne: [{ $ifNull: ['$$paymentFlat', null] }, null] },
                        { $eq: ['$flat', '$$paymentFlat'] },
                      ],
                    },
                    {
                      $and: [
                        { $eq: ['$$paymentUnitType', 'shop'] },
                        { $ne: [{ $ifNull: ['$$paymentShop', null] }, null] },
                        { $eq: ['$shop', '$$paymentShop'] },
                      ],
                    },
                  ],
                },
              ],
            },
          },
        },
        { $project: { status: 1, unitType: 1, flat: 1, shop: 1 } },
      ],
      as: 'linkedBill',
    },
  },
  { $unwind: '$linkedBill' },
  {
    $match: {
      $expr: {
        $or: [
          {
            $and: [
              { $eq: ['$status', 'completed'] },
              { $eq: ['$linkedBill.status', 'paid'] },
            ],
          },
          {
            $and: [
              { $eq: ['$status', 'pending_verification'] },
              { $in: ['$linkedBill.status', ['unpaid', 'overdue']] },
            ],
          },
        ],
      },
    },
  },
  {
    $group: {
      _id: flatId
        ? '$status'
        : {
            status: '$status',
            unitType: effectiveUnitTypeExpr('$'),
          },
      count: { $sum: 1 },
      amount: { $sum: '$amount' },
    },
  },
];

const summarizeBills = (bills, now) => {
  let count = 0;
  let billedAmount = 0;
  let outstandingAmount = 0;
  let overdueCount = 0;
  let overdueAmount = 0;
  let nextDueDate = null;

  for (const bill of bills) {
    count += 1;
    const total = Number(bill.totalAmount) || 0;
    billedAmount = roundCurrency(billedAmount + total);
    const due = new Date(bill.dueDate);
    const isOverdue =
      bill.status === 'overdue' || (bill.status === 'unpaid' && due < now);
    if (bill.status !== 'paid') {
      outstandingAmount = roundCurrency(outstandingAmount + total);
    }
    if (isOverdue) {
      overdueCount += 1;
      overdueAmount = roundCurrency(overdueAmount + total);
    }
    if (bill.status === 'unpaid' && due >= now) {
      if (!nextDueDate || due < nextDueDate) {
        nextDueDate = due;
      }
    }
  }
  return {
    count,
    billedAmount,
    outstandingAmount,
    overdueCount,
    overdueAmount,
    nextDueDate,
  };
};

const formatBillSummary = (billSummary = {}, nextDueDate = null) => ({
  count: billSummary.count || 0,
  billedAmount: billSummary.billedAmount || 0,
  outstandingAmount: billSummary.outstandingAmount || 0,
  overdueCount: billSummary.overdueCount || 0,
  overdueAmount: billSummary.overdueAmount || 0,
  nextDueDate,
});

const isShopUnitRecord = (record, shopId) => {
  if (!record || idString(record.shop) !== shopId) return false;
  const effectiveUnitType = record.unitType || (record.shop ? 'shop' : 'flat');
  return effectiveUnitType === 'shop';
};

const matchesShopEntitySociety = (bill, payment, shop) => {
  const shopSociety = idString(shop?.society);
  const billSociety = idString(bill?.society);
  const paymentSociety = idString(payment?.society);
  if (billSociety && paymentSociety && billSociety !== paymentSociety) return false;
  if (shopSociety && billSociety && shopSociety !== billSociety) return false;
  if (shopSociety && paymentSociety && shopSociety !== paymentSociety) return false;
  return true;
};

const buildShopDashboardCards = ({ shops, bills, payments, payerId, now }) => {
  const validShopBills = [];
  const billById = new Map();
  const billsByShop = new Map();
  const paymentsByShop = new Map();

  for (const bill of bills) {
    const shopId = idString(bill.shop);
    if (!shopId || !isShopUnitRecord(bill, shopId)) continue;
    validShopBills.push(bill);
    billById.set(String(bill._id), bill);
    if (!billsByShop.has(shopId)) billsByShop.set(shopId, []);
    billsByShop.get(shopId).push(bill);
  }
  for (const payment of payments) {
    const shopId = idString(payment.shop);
    if (!shopId || !isShopUnitRecord(payment, shopId)) continue;
    if (!paymentsByShop.has(shopId)) paymentsByShop.set(shopId, []);
    paymentsByShop.get(shopId).push(payment);
  }

  return shops.map((shop) => {
    const shopId = String(shop._id);
    const shopBills = billsByShop.get(shopId) || [];
    const shopPayments = paymentsByShop.get(shopId) || [];

    let completedAmount = 0;
    let pendingCount = 0;
    let pendingAmount = 0;
    for (const payment of shopPayments) {
      const linkedBill = billById.get(idString(payment.bill));
      if (
        !linkedBill ||
        !isShopUnitRecord(linkedBill, shopId) ||
        !matchesShopEntitySociety(linkedBill, payment, shop)
      ) {
        continue;
      }
      if (payment.status === 'completed' && linkedBill.status === 'paid') {
        completedAmount = roundCurrency(completedAmount + (Number(payment.amount) || 0));
      } else if (
        payment.status === 'pending_verification' &&
        (!payerId || idString(payment.payer) === String(payerId)) &&
        ['unpaid', 'overdue'].includes(linkedBill.status)
      ) {
        pendingCount += 1;
        pendingAmount = roundCurrency(pendingAmount + (Number(payment.amount) || 0));
      }
    }

    const currentBillDoc = shopBills.find((b) => b.status !== 'paid') || shopBills[0] || null;
    return {
      shop: toShopDTO(shop),
      bills: summarizeBills(shopBills, now),
      collections: { completedAmount },
      pendingPaymentVerifications: {
        count: pendingCount,
        amount: pendingAmount,
      },
      currentBill: currentBillDoc ? toBillDTO(currentBillDoc, null, shop) : null,
      recentBills: shopBills.slice(0, 5).map((bill) => toBillDTO(bill, null, shop)),
      recentPayments: shopPayments.slice(0, 5).map(toPaymentDTO),
    };
  });
};

const fetchOwnedShopsDashboardData = async ({ societyObjectId, ownShopIds, payerId, now }) => {
  const shopObjectIds = ownShopIds.map((id) => new mongoose.Types.ObjectId(id));
  const shopMatch = shopObjectIds.length === 1 ? shopObjectIds[0] : { $in: shopObjectIds };
  const [shops, shopBills, shopPayments] = await Promise.all([
    Shop.find({ _id: { $in: shopObjectIds }, society: societyObjectId }).sort({
      shopNumber: 1,
    }),
    Bill.find({ society: societyObjectId, shop: shopMatch })
      .populate('shop')
      .sort({ billingYear: -1, billingMonth: -1, createdAt: -1 }),
    Payment.find({
      society: societyObjectId,
      shop: shopMatch,
      status: { $in: ['initiated', 'pending_verification', 'completed', 'rejected', 'failed'] },
      ...(payerId
        ? {
            $or: [
              { status: { $ne: 'pending_verification' } },
              { status: 'pending_verification', payer: payerId },
            ],
          }
        : {}),
    })
      .populate('shop', 'shopNumber shopName')
      .populate('bill', 'billNumber billingMonth billingYear unitType')
      .sort({ createdAt: -1 }),
  ]);

  const cards = buildShopDashboardCards({
    shops,
    bills: shopBills,
    payments: shopPayments,
    payerId,
    now,
  });
  return { shops, shopBills, shopPayments, cards };
};

const dashboard = async ({ societyId, membership }) => {
  const societyObjectId = new mongoose.Types.ObjectId(societyId);
  const now = new Date();

  if (membership.role === SHOP_OWNER_ROLE) {
    const ownShopIds = assertShopOwnerShops(membership);
    const payerId = new mongoose.Types.ObjectId(membership.userId);
    const { shops, shopBills, shopPayments, cards } = await fetchOwnedShopsDashboardData({
      societyObjectId,
      ownShopIds,
      payerId,
      now,
    });
    const shopById = new Map(shops.map((shop) => [String(shop._id), shop]));
    const completedAmount = roundCurrency(
      cards.reduce((sum, card) => sum + card.collections.completedAmount, 0)
    );
    const pendingCount = cards.reduce(
      (sum, card) => sum + card.pendingPaymentVerifications.count,
      0
    );
    const pendingAmount = roundCurrency(
      cards.reduce((sum, card) => sum + card.pendingPaymentVerifications.amount, 0)
    );

    return {
      role: membership.role,
      shopIds: ownShopIds,
      shops: cards,
      bills: summarizeBills(shopBills, now),
      collections: { completedAmount },
      pendingPaymentVerifications: { count: pendingCount, amount: pendingAmount },
      recentBills: shopBills
        .slice(0, 10)
        .map((bill) => toBillDTO(bill, null, shopById.get(idString(bill.shop)) || bill.shop)),
      recentPayments: shopPayments.slice(0, 10).map(toPaymentDTO),
    };
  }

  const isResident = membership.role === RESIDENT_ROLE;
  const flatId = isResident
    ? new mongoose.Types.ObjectId(assertResidentFlat(membership))
    : null;
  const ownShopIds = isResident ? getOwnShopIds(membership) : [];
  const billMatch = {
    society: societyObjectId,
    ...(flatId ? { flat: flatId } : {}),
  };

  const [
    billAggregates,
    paymentAggregates,
    flatCount,
    shopTotalCount,
    shopActiveCount,
    recentBills,
    recentPayments,
    residentShopData,
  ] = await Promise.all([
    Bill.aggregate(
      dashboardBillPipeline({ societyId: societyObjectId, flatId, now })
    ),
    Payment.aggregate(
      dashboardPaymentPipeline({
        societyId: societyObjectId,
        flatId,
        payerId: isResident
          ? new mongoose.Types.ObjectId(membership.userId)
          : null,
      })
    ),
    isResident
      ? Promise.resolve(null)
      : Flat.countDocuments({ society: societyObjectId }),
    isResident
      ? Promise.resolve(null)
      : Shop.countDocuments({ society: societyObjectId }),
    isResident
      ? Promise.resolve(null)
      : Shop.countDocuments({ society: societyObjectId, isActive: true }),
    Bill.find(billMatch)
      .populate('flat')
      .populate('shop')
      .sort({ billingYear: -1, billingMonth: -1, createdAt: -1 })
      .limit(5),
    Payment.find({
      ...billMatch,
      status: {
        $in: [
          'initiated',
          'pending_verification',
          'completed',
          'rejected',
          'failed',
        ],
      },
    })
      .populate('flat', 'wing flatNumber')
      .populate('shop', 'shopNumber shopName')
      .populate('bill', 'billNumber billingMonth billingYear unitType')
      .sort({ createdAt: -1 })
      .limit(10),
    isResident && ownShopIds.length > 0
      ? fetchOwnedShopsDashboardData({
          societyObjectId,
          ownShopIds,
          payerId: new mongoose.Types.ObjectId(membership.userId),
          now,
        })
      : Promise.resolve(null),
  ]);

  const aggregate = billAggregates[0] || {};
  const billSummary = aggregate.totals?.[0] || {};
  const nextDueDate = aggregate.nextDueDate?.[0]?.dueDate || null;
  const flatSummary = aggregate.flatCompliance?.[0] || {};
  const shopComplianceRaw = aggregate.shopCompliance?.[0] || {};
  const paymentTotals = paymentAggregates.reduce(
    (summary, payment) => {
      const status =
        typeof payment._id === 'object' && payment._id !== null
          ? payment._id.status
          : payment._id;
      const unitType =
        typeof payment._id === 'object' && payment._id !== null
          ? payment._id.unitType
          : 'flat';
      const target = unitType === 'shop' ? summary.shop : summary.residential;

      if (status === 'completed') {
        summary.combined.completedAmount = roundCurrency(
          summary.combined.completedAmount + (payment.amount || 0)
        );
        target.completedAmount = roundCurrency(
          target.completedAmount + (payment.amount || 0)
        );
      }
      if (status === 'pending_verification') {
        summary.combined.pendingCount += payment.count || 0;
        summary.combined.pendingAmount = roundCurrency(
          summary.combined.pendingAmount + (payment.amount || 0)
        );
        target.pendingCount += payment.count || 0;
        target.pendingAmount = roundCurrency(
          target.pendingAmount + (payment.amount || 0)
        );
      }
      return summary;
    },
    {
      combined: { completedAmount: 0, pendingCount: 0, pendingAmount: 0 },
      residential: { completedAmount: 0, pendingCount: 0, pendingAmount: 0 },
      shop: { completedAmount: 0, pendingCount: 0, pendingAmount: 0 },
    }
  );

  const result = {
    role: membership.role,
    ...(isResident
      ? {
          flatId: String(flatId),
          ...(residentShopData
            ? {
                shopIds: ownShopIds,
                shops: residentShopData.cards,
              }
            : {}),
        }
      : {
          flats: { total: flatCount },
          shops: { total: shopTotalCount || 0, active: shopActiveCount || 0 },
        }),
    bills: formatBillSummary(billSummary, nextDueDate),
    collections: { completedAmount: paymentTotals.combined.completedAmount },
    pendingPaymentVerifications: {
      count: paymentTotals.combined.pendingCount,
      amount: paymentTotals.combined.pendingAmount,
    },
    recentBills: recentBills.map((bill) => toBillDTO(bill, bill.flat, bill.shop)),
    recentPayments: recentPayments.map(toPaymentDTO),
  };

  if (!isResident) {
    const hasFacetedUnits =
      Array.isArray(aggregate.residentialTotals) ||
      Array.isArray(aggregate.shopTotals);
    const residentialBillRaw = hasFacetedUnits
      ? aggregate.residentialTotals?.[0] || {}
      : billSummary;
    const shopBillRaw = hasFacetedUnits ? aggregate.shopTotals?.[0] || {} : {};
    const residentialNextDueDate = hasFacetedUnits
      ? aggregate.residentialNextDueDate?.[0]?.dueDate || null
      : nextDueDate;
    const shopNextDueDate = hasFacetedUnits
      ? aggregate.shopNextDueDate?.[0]?.dueDate || null
      : null;

    result.flatCompliance = {
      billedFlats: flatSummary.billedFlats || 0,
      fullyPaidFlats: flatSummary.fullyPaidFlats || 0,
      flatsWithOutstanding: flatSummary.flatsWithOutstanding || 0,
      overdueFlats: flatSummary.overdueFlats || 0,
    };
    result.shopCompliance = {
      billedShops: shopComplianceRaw.billedShops || 0,
      fullyPaidShops: shopComplianceRaw.fullyPaidShops || 0,
      shopsWithOutstanding: shopComplianceRaw.shopsWithOutstanding || 0,
      overdueShops: shopComplianceRaw.overdueShops || 0,
    };
    result.residentialSummary = {
      bills: formatBillSummary(residentialBillRaw, residentialNextDueDate),
      collections: { completedAmount: paymentTotals.residential.completedAmount },
      pendingPaymentVerifications: {
        count: paymentTotals.residential.pendingCount,
        amount: paymentTotals.residential.pendingAmount,
      },
      compliance: result.flatCompliance,
    };
    result.shopSummary = {
      bills: formatBillSummary(shopBillRaw, shopNextDueDate),
      collections: { completedAmount: paymentTotals.shop.completedAmount },
      pendingPaymentVerifications: {
        count: paymentTotals.shop.pendingCount,
        amount: paymentTotals.shop.pendingAmount,
      },
      compliance: result.shopCompliance,
    };
    result.combinedSummary = {
      bills: result.bills,
      collections: result.collections,
      pendingPaymentVerifications: result.pendingPaymentVerifications,
    };
  }
  return result;
};

module.exports = {
  calculateBillCharges,
  listFlats,
  getFlat,
  listShops,
  getShop,
  createShop,
  updateShop,
  getMaintenanceConfig,
  updateMaintenanceConfig,
  getShopMaintenanceConfig,
  updateShopMaintenanceConfig,
  generateBills,
  generateShopBills,
  listBills,
  getBill,
  listPayments,
  submitOfflinePayment,
  verifyOfflinePayment,
  createRazorpayOrder,
  verifyRazorpayPayment,
  processRazorpayWebhook,
  claimWebhookEvent,
  markWebhookEvent,
  buildShopDashboardCards,
  dashboardPaymentPipeline,
  listReceipts,
  getReceipt,
  dashboard,
};
