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
  maintenanceRateOverride: flat.maintenanceRateOverride ?? null,
  parkingChargeOverride: flat.parkingChargeOverride ?? null,
});

const toBillDTO = (bill, flat = null) => ({
  id: idString(bill._id),
  societyId: idString(bill.society),
  flatId: idString(flat || bill.flat),
  flat: flat && typeof flat === 'object' && flat.flatNumber
    ? toFlatDTO(flat)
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
});

const toPaymentDTO = (payment) => ({
  id: idString(payment._id),
  societyId: idString(payment.society),
  flatId: idString(payment.flat),
  flatNumber: payment.flat?.flatNumber ?? null,
  wing: payment.flat?.wing ?? null,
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
});

const toReceiptDTO = (receipt) => ({
  id: idString(receipt._id),
  societyId: idString(receipt.society),
  flatId: idString(receipt.flat),
  billId: idString(receipt.bill),
  paymentId: idString(receipt.payment),
  chargeType: receipt.chargeType ?? 'legacy_combined',
  receiptNumber: receipt.receiptNumber,
  amountReceived: receipt.amountReceived,
  paymentDate: receipt.paymentDate,
  issuedAt: receipt.issuedAt,
});

const toMaintenanceConfigDTO = (society) => {
  const config = society.maintenanceConfig || {};
  return {
    maintenanceMethod: config.maintenanceMethod ?? null,
    fixedMonthlyAmount: config.fixedMonthlyAmount ?? null,
    bhkRates: config.bhkRates ?? [],
    paymentCycle: config.paymentCycle ?? 'monthly',
    interestRate: config.interestRate ?? null,
    gracePeriodDays: config.gracePeriodDays ?? null,
    maintenancePerSqFt: config.maintenancePerSqFt ?? 0,
    parkingPerSlot: config.parkingPerSlot ?? 0,
    waterPerSqFt: config.waterPerSqFt ?? 0,
    sinkingFundPerSqFt: config.sinkingFundPerSqFt ?? 0,
    repairFundPerSqFt: config.repairFundPerSqFt ?? 0,
    otherPerFlat: config.otherPerFlat ?? 0,
    dueDay: config.dueDay ?? 10,
  };
};

module.exports = {
  toFlatDTO,
  toBillDTO,
  toPaymentDTO,
  toReceiptDTO,
  toMaintenanceConfigDTO,
};
