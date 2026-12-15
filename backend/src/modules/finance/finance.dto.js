const idString = (value) => {
  if (!value) return null;
  return String(value._id || value);
};

const toFlatDTO = (flat) => ({
  id: idString(flat._id),
  societyId: idString(flat.society),
  wing: flat.wing,
  flatNumber: flat.flatNumber,
  floor: flat.floor ?? null,
  areaSqFt: flat.areaSqFt ?? null,
  flatType: flat.flatType ?? null,
  parkingNumber: flat.parkingNumber ?? null,
});

const toShopDTO = (shop) => ({
  id: idString(shop._id),
  societyId: idString(shop.society),
  shopNumber: shop.shopNumber,
  shopName: shop.shopName ?? null,
  isActive: shop.isActive !== false,
});

const resolveUnitType = (record) => {
  if (record?.unitType === 'shop' || record?.unitType === 'flat') {
    return record.unitType;
  }
  return record?.shop ? 'shop' : 'flat';
};

const toBillDTO = (bill, flat = null, shop = null) => {
  const unitType = resolveUnitType(bill);
  return {
    id: idString(bill._id),
    societyId: idString(bill.society),
    unitType,
    transactionCategory: unitType === 'shop' ? 'commercial' : 'residential',
    flatId: idString(flat || bill.flat),
    flat: flat && typeof flat === 'object' && flat.flatNumber
      ? toFlatDTO(flat)
      : null,
    shopId: idString(shop || bill.shop),
    shop: shop && typeof shop === 'object' && shop.shopNumber
      ? toShopDTO(shop)
      : null,
    billNumber: bill.billNumber,
    billingMonth: bill.billingMonth,
    billingYear: bill.billingYear,
    chargeBreakdown: {
      maintenance: bill.chargeBreakdown.maintenance,
      water: bill.chargeBreakdown.water,
      sinkingFund: bill.chargeBreakdown.sinkingFund,
      repairFund: bill.chargeBreakdown.repairFund,
      parking: bill.chargeBreakdown.parking,
      other: bill.chargeBreakdown.other,
    },
    totalAmount: bill.totalAmount,
    dueDate: bill.dueDate,
    status:
      bill.status === 'unpaid' && new Date(bill.dueDate) < new Date()
        ? 'overdue'
        : bill.status,
    billingCalculationSnapshot: bill.billingCalculationSnapshot,
    createdAt: bill.createdAt || null,
  };
};

const toPaymentDTO = (payment) => {
  const unitType = resolveUnitType(payment);
  return {
    id: idString(payment._id),
    societyId: idString(payment.society),
    unitType,
    transactionCategory: unitType === 'shop' ? 'commercial' : 'residential',
    flatId: idString(payment.flat),
    flatNumber: payment.flat?.flatNumber ?? null,
    wing: payment.flat?.wing ?? null,
    shopId: idString(payment.shop),
    shopNumber: payment.shop?.shopNumber ?? null,
    shopName: payment.shop?.shopName ?? null,
    billId: idString(payment.bill),
    billNumber: payment.bill?.billNumber ?? null,
    billingMonth: payment.bill?.billingMonth ?? null,
    billingYear: payment.bill?.billingYear ?? null,
    paymentMethod: payment.paymentMethod,
    offlineMode: payment.offlineMode ?? null,
    amount: payment.amount,
    transactionReference: payment.transactionReference ?? null,
    status: payment.status,
    verification: {
      verificationDate: payment.verification?.verificationDate ?? null,
      rejectionReason: payment.verification?.rejectionReason ?? null,
    },
    createdAt: payment.createdAt || null,
  };
};

const toReceiptDTO = (receipt) => {
  const unitType = resolveUnitType(receipt);
  return {
    id: idString(receipt._id),
    societyId: idString(receipt.society),
    unitType,
    transactionCategory: unitType === 'shop' ? 'commercial' : 'residential',
    flatId: idString(receipt.flat),
    flatNumber: receipt.flat?.flatNumber ?? null,
    wing: receipt.flat?.wing ?? null,
    shopId: idString(receipt.shop),
    shopNumber: receipt.shop?.shopNumber ?? null,
    shopName: receipt.shop?.shopName ?? null,
    billId: idString(receipt.bill),
    billNumber: receipt.bill?.billNumber ?? null,
    billingMonth: receipt.bill?.billingMonth ?? null,
    billingYear: receipt.bill?.billingYear ?? null,
    paymentId: idString(receipt.payment),
    chargeType: receipt.chargeType ?? 'legacy_combined',
    receiptNumber: receipt.receiptNumber,
    amountReceived: receipt.amountReceived,
    paymentDate: receipt.paymentDate,
    issuedAt: receipt.issuedAt,
  };
};

const toMaintenanceConfigDTO = (society) => {
  const config = society.maintenanceConfig || {};
  return {
    maintenanceMethod: config.maintenanceMethod ?? null,
    fixedMonthlyAmount: config.fixedMonthlyAmount ?? null,
    bhkRates: config.bhkRates ?? [],
    paymentCycle: config.paymentCycle ?? 'monthly',
    interestRate: config.interestRate ?? null,
    gracePeriodDays: config.gracePeriodDays ?? null,
    parkingPerSlot: config.parkingPerSlot ?? 0,
    dueDay: config.dueDay ?? 10,
  };
};

const toShopMaintenanceConfigDTO = (society) => {
  const config = society.shopMaintenanceConfig || {};
  return {
    fixedMonthlyAmount: config.fixedMonthlyAmount ?? null,
    paymentCycle: config.paymentCycle ?? 'monthly',
    dueDay: config.dueDay ?? 10,
    interestRate: config.interestRate ?? null,
    gracePeriodDays: config.gracePeriodDays ?? null,
    interestEnabled: false,
  };
};

module.exports = {
  toFlatDTO,
  toShopDTO,
  toBillDTO,
  toPaymentDTO,
  toReceiptDTO,
  toMaintenanceConfigDTO,
  toShopMaintenanceConfigDTO,
};
