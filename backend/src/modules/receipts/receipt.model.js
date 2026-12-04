const mongoose = require('mongoose');
const { enforceAppendOnly } = require('../../utils/schemaGuards');

const receiptSchema = new mongoose.Schema(
  {
    society: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Society',
      required: [true, 'Society reference is required'],
      immutable: true,
    },
    flat: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Flat',
      required: [true, 'Flat reference is required'],
      immutable: true,
    },
    bill: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Bill',
      required: [true, 'Bill reference is required'],
      immutable: true,
    },
    payment: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Payment',
      required: [true, 'Payment reference is required'],
      immutable: true,
    },
    chargeType: {
      type: String,
      required: [true, 'Receipt charge type is required'],
      enum: ['maintenance', 'parking'],
      immutable: true,
    },
    receiptNumber: {
      type: String,
      required: [true, 'Receipt number is required'],
      trim: true,
      immutable: true,
    },
    amountReceived: {
      type: Number,
      required: [true, 'Amount received is required'],
      min: [0.01, 'Amount received must be greater than zero'],
      immutable: true,
    },
    paymentDate: {
      type: Date,
      required: [true, 'Payment date is required'],
      immutable: true,
    },
    issuedAt: {
      type: Date,
      default: Date.now,
      required: true,
      immutable: true,
    },
  },
  {
    timestamps: true,
  }
);

// Compound unique index for receiptNumber within society
receiptSchema.index({ society: 1, receiptNumber: 1 }, { unique: true });

// A combined payment may issue one receipt per charge type.
receiptSchema.index(
  { bill: 1, payment: 1, chargeType: 1 },
  { unique: true, name: 'bill_payment_charge_type_unique' }
);

// Resident / flat receipt list and society collection report queries
receiptSchema.index({ society: 1, flat: 1, issuedAt: -1 });
receiptSchema.index({ society: 1, issuedAt: -1 });

// Issued receipts are append-only financial records
enforceAppendOnly(receiptSchema, 'Receipt');

const Receipt = mongoose.model('Receipt', receiptSchema);

module.exports = Receipt;
