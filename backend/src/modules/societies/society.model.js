const mongoose = require('mongoose');

const bhkRateSchema = new mongoose.Schema({
  bhkType: {
    type: String,
    required: true,
    trim: true,
    uppercase: true,
    match: [/^[1-9][0-9]*BHK$/, 'BHK type must be like 1BHK or 2BHK'],
  },
  amount: { type: Number, required: true, min: [0.01, 'BHK maintenance amount must be positive'] },
}, { _id: false });

const maintenanceConfigSchema = new mongoose.Schema(
  {
    maintenanceMethod: { type: String, enum: ['fixed_per_flat', 'by_bhk'] },
    fixedMonthlyAmount: { type: Number, min: [0.01, 'Maintenance amount must be positive'] },
    bhkRates: { type: [bhkRateSchema], default: undefined },
    paymentCycle: { type: String, enum: ['monthly'], default: 'monthly' },
    interestRate: { type: Number, min: 0 },
    gracePeriodDays: { type: Number, min: 0, validate: Number.isInteger },
    parkingPerSlot: { type: Number, min: 0, default: 0 },
    dueDay: { type: Number, min: 1, max: 28, default: 10 },
  },
  { _id: false }
);

const shopMaintenanceConfigSchema = new mongoose.Schema(
  {
    fixedMonthlyAmount: {
      type: Number,
      min: [0.01, 'Shop maintenance amount must be positive'],
    },
    paymentCycle: { type: String, enum: ['monthly'], default: 'monthly' },
    dueDay: {
      type: Number,
      min: [1, 'Shop due day must be between 1 and 28'],
      max: [28, 'Shop due day must be between 1 and 28'],
      default: 10,
      validate: {
        validator: (value) => value === undefined || value === null || Number.isInteger(value),
        message: 'Shop due day must be an integer',
      },
    },
    interestRate: { type: Number, min: 0 },
    gracePeriodDays: {
      type: Number,
      min: 0,
      validate: {
        validator: (value) => value === undefined || value === null || Number.isInteger(value),
        message: 'Shop grace period days must be an integer',
      },
    },
  },
  { _id: false }
);

maintenanceConfigSchema.pre('validate', function validateSelectedMaintenanceMethod() {
  if (this.maintenanceMethod === 'fixed_per_flat' && !(this.fixedMonthlyAmount > 0)) {
    this.invalidate('fixedMonthlyAmount', 'A positive fixed monthly amount is required');
  }
  if (this.maintenanceMethod === 'by_bhk' && (!this.bhkRates || this.bhkRates.length === 0)) {
    this.invalidate('bhkRates', 'At least one BHK maintenance rate is required');
  }
});

const societySchema = new mongoose.Schema(
  {
    name: {
      type: String,
      required: [true, 'Society name is required'],
      trim: true,
    },
    code: {
      type: String,
      required: [true, 'Society code is required'],
      uppercase: true,
      trim: true,
      match: [/^[A-Z0-9]{2,12}$/, 'Society code must be 2-12 alphanumeric characters'],
    },
    registrationNumber: {
      type: String,
      trim: true,
      default: null,
    },
    address: {
      type: String,
      required: [true, 'Address is required'],
      trim: true,
    },
    city: {
      type: String,
      required: [true, 'City is required'],
      trim: true,
    },
    state: {
      type: String,
      required: [true, 'State is required'],
      trim: true,
    },
    pincode: {
      type: String,
      required: [true, 'Pincode is required'],
      trim: true,
    },
    totalWings: {
      type: Number,
      default: 0,
      min: [0, 'Total wings cannot be negative'],
    },
    totalFlats: {
      type: Number,
      default: 0,
      min: [0, 'Total flats cannot be negative'],
      validate: { validator: Number.isInteger, message: 'Total flats must be an integer' },
    },
    totalShops: {
      type: Number,
      default: 0,
      min: [0, 'Total shops cannot be negative'],
      validate: { validator: Number.isInteger, message: 'Total shops must be an integer' },
    },
    wings: {
      type: [{ type: String, trim: true }],
      default: [],
    },
    maintenanceConfig: {
      type: maintenanceConfigSchema,
      default: () => ({}),
    },
    shopMaintenanceConfig: {
      type: shopMaintenanceConfigSchema,
      default: () => ({}),
    },
    isActive: {
      type: Boolean,
      default: true,
    },
        activationCodeHash: {
      type: String,
      default: null,
      select: false,
      validate: {
        validator: (value) =>
          value === null || /^[a-f0-9]{64}$/.test(value),
        message: 'Society activation code hash is invalid',
      },
    },
    activationCodeEnabled: {
      type: Boolean,
      default: false,
    },
  },
  {
    timestamps: true,
  }
);

societySchema.index({ code: 1 }, { unique: true, sparse: true });

const Society = mongoose.model('Society', societySchema);

module.exports = Society;
