const mongoose = require('mongoose');
const { protectImmutableFields } = require('../../utils/schemaGuards');

const IMMUTABLE_BILL_FIELDS = Object.freeze([
  'society',
  'unitType',
  'flat',
  'shop',
  'billNumber',
  'billingMonth',
  'billingYear',
  'billingCalculationSnapshot',
  'chargeBreakdown',
  'totalAmount',
  'dueDate',
]);

const chargeBreakdownSchema = new mongoose.Schema(
  {
    maintenance: {
      type: Number,
      default: 0,
      min: [0, 'Maintenance charge cannot be negative'],
    },
    water: {
      type: Number,
      default: 0,
      min: [0, 'Water charge cannot be negative'],
    },
    sinkingFund: {
      type: Number,
      default: 0,
      min: [0, 'Sinking fund cannot be negative'],
    },
    repairFund: {
      type: Number,
      default: 0,
      min: [0, 'Repair fund cannot be negative'],
    },
    parking: {
      type: Number,
      default: 0,
      min: [0, 'Parking charge cannot be negative'],
    },
    other: {
      type: Number,
      default: 0,
      min: [0, 'Other charges cannot be negative'],
    },
  },
  { _id: false }
);

const billSchema = new mongoose.Schema(
  {
    society: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Society',
      required: [true, 'Society reference is required'],
      immutable: true,
    },
    unitType: {
      type: String,
      enum: {
        values: ['flat', 'shop'],
        message: '{VALUE} is not a valid unit type',
      },
      default: function () {
        return this.shop ? 'shop' : 'flat';
      },
      required: [true, 'Unit type is required'],
      immutable: true,
    },
    flat: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Flat',
      required: [
        function () {
          return (this.unitType || (this.shop ? 'shop' : 'flat')) === 'flat';
        },
        'Flat reference is required',
      ],
      default: null,
      immutable: true,
    },
    shop: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Shop',
      required: [
        function () {
          return this.unitType === 'shop';
        },
        'Shop reference is required',
      ],
      default: null,
      immutable: true,
    },
    billingMonth: {
      type: Number,
      required: [true, 'Billing month is required'],
      min: [1, 'Billing month must be between 1 and 12'],
      max: [12, 'Billing month must be between 1 and 12'],
      immutable: true,
      validate: {
        validator: Number.isInteger,
        message: 'Billing month must be an integer',
      },
    },
    billingYear: {
      type: Number,
      required: [true, 'Billing year is required'],
      min: [2000, 'Billing year must be 2000 or later'],
      immutable: true,
      validate: {
        validator: Number.isInteger,
        message: 'Billing year must be an integer',
      },
    },
    billNumber: {
      type: String,
      required: [true, 'Bill number is required'],
      trim: true,
      immutable: true,
    },
    chargeBreakdown: {
      type: chargeBreakdownSchema,
      required: [true, 'Charge breakdown is required'],
      default: () => ({}),
      immutable: true,
    },
    totalAmount: {
      type: Number,
      required: [true, 'Total amount is required'],
      min: [0, 'Total amount cannot be negative'],
      immutable: true,
    },
    dueDate: {
      type: Date,
      required: [true, 'Due date is required'],
      immutable: true,
    },
    billingCalculationSnapshot: {
      type: mongoose.Schema.Types.Mixed,
      required: [true, 'Billing calculation snapshot is required'],
      immutable: true,
      validate: {
        validator: (value) =>
          Boolean(value) &&
          typeof value === 'object' &&
          !Array.isArray(value) &&
          Object.keys(value).length > 0,
        message: 'Billing calculation snapshot must be a non-empty object',
      },
    },
    status: {
      type: String,
      required: [true, 'Bill status is required'],
      enum: {
        values: ['unpaid', 'paid', 'overdue'],
        message: '{VALUE} is not a valid bill status',
      },
      default: 'unpaid',
    },
  },
  {
    timestamps: true,
  }
);

billSchema.pre('validate', function validateUnitReference() {
  if (!this.unitType) {
    this.unitType = this.shop ? 'shop' : 'flat';
  }
  if (this.flat && this.shop) {
    this.invalidate('shop', 'A bill cannot reference both a flat and a shop');
  }
  if (this.unitType === 'flat' && this.shop) {
    this.invalidate('shop', 'A flat bill cannot reference a shop');
  }
  if (this.unitType === 'shop' && this.flat) {
    this.invalidate('flat', 'A shop bill cannot reference a flat');
  }
});

// Compound unique index: unique bill number within a society
billSchema.index({ society: 1, billNumber: 1 }, { unique: true });

// Compound unique index: one bill per flat per billing cycle (partial so shop bills may omit flat)
billSchema.index(
  { society: 1, flat: 1, billingYear: 1, billingMonth: 1 },
  {
    unique: true,
    partialFilterExpression: { flat: { $type: 'objectId' } },
    name: 'one_bill_per_flat_cycle',
  }
);

// Compound unique index: one bill per shop per billing cycle
billSchema.index(
  { society: 1, shop: 1, billingYear: 1, billingMonth: 1 },
  {
    unique: true,
    partialFilterExpression: { shop: { $type: 'objectId' } },
    name: 'one_bill_per_shop_cycle',
  }
);

// Society pending/overdue bills sorted by due date
billSchema.index({ society: 1, status: 1, dueDate: 1 });
billSchema.index({ society: 1, unitType: 1, billingYear: -1, billingMonth: -1 });

// Flat and shop bill histories ordered by billing period
billSchema.index({ flat: 1, status: 1, billingYear: -1, billingMonth: -1 });
billSchema.index({ shop: 1, status: 1, billingYear: -1, billingMonth: -1 });

// Protect immutable fields across save() and all query update methods
protectImmutableFields(billSchema, IMMUTABLE_BILL_FIELDS, 'Bill');

const Bill = mongoose.model('Bill', billSchema);
Bill.IMMUTABLE_FIELDS = IMMUTABLE_BILL_FIELDS;

module.exports = Bill;
