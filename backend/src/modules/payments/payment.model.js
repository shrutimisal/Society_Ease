const mongoose = require('mongoose');
const {
  protectImmutableFields,
  extractUpdatePaths,
  getUpdateFieldValue,
} = require('../../utils/schemaGuards');

const IMMUTABLE_PAYMENT_FIELDS = Object.freeze([
  'society',
  'unitType',
  'flat',
  'shop',
  'bill',
  'payer',
  'paymentMethod',
  'amount',
  'offlineMode',
]);

const OFFLINE_MODES = Object.freeze([
  'upi',
  'bank_transfer',
  'cheque',
  'dd',
  'cash',
  'other',
]);

const verificationDetailsSchema = new mongoose.Schema(
  {
    verifiedBy: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      default: null,
    },
    verificationDate: {
      type: Date,
      default: null,
    },
    rejectionReason: {
      type: String,
      trim: true,
      default: null,
    },
  },
  { _id: false }
);

const paymentSchema = new mongoose.Schema(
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
    bill: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Bill',
      required: [true, 'Bill reference is required'],
      immutable: true,
    },
    payer: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: [true, 'Payer user reference is required'],
      immutable: true,
    },
    paymentMethod: {
      type: String,
      required: [true, 'Payment method is required'],
      enum: {
        values: ['online', 'offline'],
        message: '{VALUE} is not a valid payment method',
      },
      immutable: true,
    },
    offlineMode: {
      type: String,
      enum: {
        values: OFFLINE_MODES,
        message: '{VALUE} is not a valid offline payment mode',
      },
      default: null,
      immutable: true,
    },
    amount: {
      type: Number,
      required: [true, 'Payment amount is required'],
      min: [0.01, 'Payment amount must be greater than zero'],
      immutable: true,
    },
    transactionReference: {
      type: String,
      trim: true,
      default: null,
    },
    gatewayOrderId: {
      type: String,
      trim: true,
      default: null,
    },
    gatewayPaymentId: {
      type: String,
      trim: true,
      default: null,
    },
    gatewayCurrency: {
      type: String,
      trim: true,
      default: null,
    },
    gatewayAmount: {
      type: Number,
      min: [1, 'Gateway amount must be positive when present'],
      default: null,
    },
    gatewayStatus: {
      type: String,
      enum: [
        'created',
        'attempted',
        'authorized',
        'captured',
        'paid',
        'failed',
        'uncertain',
      ],
      default: null,
    },
    gatewayOrderState: {
      type: String,
      enum: ['not_started', 'creating', 'created', 'uncertain', 'failed'],
      default: function () {
        return this.paymentMethod === 'online' ? 'not_started' : null;
      },
    },
    status: {
      type: String,
      required: [true, 'Payment status is required'],
      enum: {
        values: [
          'initiated',
          'pending_verification',
          'completed',
          'rejected',
          'failed',
        ],
        message: '{VALUE} is not a valid payment status',
      },
      default: function () {
        return this.paymentMethod === 'offline'
          ? 'pending_verification'
          : 'initiated';
      },
    },
    verification: {
      type: verificationDetailsSchema,
      default: () => ({}),
    },
  },
  {
    timestamps: true,
  }
);

// Prevent more than one COMPLETED payment per bill via a partial unique index
paymentSchema.index(
  { bill: 1 },
  {
    unique: true,
    partialFilterExpression: { status: 'completed' },
  }
);

// Prevent reusing the same offline UTR/reference across active or completed payments within a society
// Cash payments without a transactionReference (null) are excluded by $type: 'string'
paymentSchema.index(
  { society: 1, transactionReference: 1 },
  {
    unique: true,
    partialFilterExpression: {
      paymentMethod: 'offline',
      transactionReference: { $type: 'string' },
      status: { $in: ['pending_verification', 'completed'] },
    },
  }
);

// Unique lookup for online gateway order IDs while ignoring null values on offline payments
paymentSchema.index(
  { gatewayOrderId: 1 },
  {
    unique: true,
    partialFilterExpression: {
      gatewayOrderId: { $type: 'string' },
    },
  }
);

// A gateway payment can only settle one local payment.
paymentSchema.index(
  { gatewayPaymentId: 1 },
  {
    unique: true,
    partialFilterExpression: { gatewayPaymentId: { $type: 'string' } },
    name: 'payment_gateway_payment_unique',
  }
);

// One active online attempt may reserve a bill. This is the database-backed
// guard that makes repeated or concurrent Pay Now requests converge.
paymentSchema.index(
  { bill: 1 },
  {
    unique: true,
    partialFilterExpression: {
      paymentMethod: 'online',
      status: 'initiated',
    },
    name: 'online_initiated_bill_unique',
  }
);

// Index for society payment queries ordered by recency
paymentSchema.index({ society: 1, createdAt: -1 });

// Society payments filtered by status (e.g. Treasurer pending_verification queue)
paymentSchema.index({ society: 1, status: 1, createdAt: -1 });

// Flat, shop, and payer payment histories
paymentSchema.index({ flat: 1, createdAt: -1 });
paymentSchema.index({ shop: 1, createdAt: -1 });
paymentSchema.index({ society: 1, unitType: 1, status: 1, createdAt: -1 });
paymentSchema.index({ payer: 1, createdAt: -1 });

// Normalize blank strings on optional reference fields before validation
paymentSchema.pre('validate', function () {
  if (!this.unitType) {
    this.unitType = this.shop ? 'shop' : 'flat';
  }
  if (this.flat && this.shop) {
    this.invalidate('shop', 'A payment cannot reference both a flat and a shop');
  }
  if (this.unitType === 'flat' && this.shop) {
    this.invalidate('shop', 'A flat payment cannot reference a shop');
  }
  if (this.unitType === 'shop' && this.flat) {
    this.invalidate('flat', 'A shop payment cannot reference a flat');
  }
  if (
    typeof this.transactionReference === 'string' &&
    this.transactionReference.trim() === ''
  ) {
    this.transactionReference = null;
  }
  if (
    typeof this.gatewayOrderId === 'string' &&
    this.gatewayOrderId.trim() === ''
  ) {
    this.gatewayOrderId = null;
  }
  if (
    typeof this.gatewayPaymentId === 'string' &&
    this.gatewayPaymentId.trim() === ''
  ) {
    this.gatewayPaymentId = null;
  }
  if (
    typeof this.gatewayCurrency === 'string' &&
    this.gatewayCurrency.trim() === ''
  ) {
    this.gatewayCurrency = null;
  }

  // Enforce strict initial statuses on creation
  if (this.isNew) {
    if (
      this.paymentMethod === 'offline' &&
      this.status !== 'pending_verification'
    ) {
      this.invalidate(
        'status',
        'Offline payments must start with status "pending_verification"'
      );
    }
    if (this.paymentMethod === 'online' && this.status !== 'initiated') {
      this.invalidate(
        'status',
        'Online payments must start with status "initiated"'
      );
    }
  }

  const hasVerificationFields = Boolean(
    this.verification &&
      (this.verification.verifiedBy ||
        this.verification.verificationDate ||
        this.verification.rejectionReason)
  );

  if (this.paymentMethod === 'online') {
    if (this.offlineMode) {
      this.invalidate(
        'offlineMode',
        'Online payments cannot specify an offline payment mode'
      );
    }

    if (hasVerificationFields) {
      this.invalidate(
        'verification.verifiedBy',
        'Online payments cannot be manually approved by Treasurer'
      );
    }

    if (
      this.status === 'pending_verification' ||
      this.status === 'rejected'
    ) {
      this.invalidate(
        'status',
        `Online payments cannot have status "${this.status}"`
      );
    }

    if (
      this.status === 'completed' &&
      (!this.gatewayOrderId || !this.gatewayPaymentId)
    ) {
      if (!this.gatewayOrderId) {
        this.invalidate(
          'gatewayOrderId',
          'Online payment completion requires gatewayOrderId'
        );
      }
      if (!this.gatewayPaymentId) {
        this.invalidate(
          'gatewayPaymentId',
          'Online payment completion requires gatewayPaymentId'
        );
      }
    }

    if (this.gatewayAmount !== null && this.gatewayAmount !== undefined) {
      if (!Number.isInteger(this.gatewayAmount) || this.gatewayAmount <= 0) {
        this.invalidate(
          'gatewayAmount',
          'Gateway amount must be a positive integer in paise'
        );
      }
    }
    if (this.gatewayCurrency && this.gatewayCurrency !== 'INR') {
      this.invalidate('gatewayCurrency', 'Online payments must use INR');
    }
  }

  if (this.paymentMethod === 'offline') {
    if (this.offlineMode !== 'cash' && !this.transactionReference) {
      this.invalidate(
        'transactionReference',
        'Transaction reference / UTR is required for non-cash offline payments'
      );
    }

    if (this.status === 'initiated') {
      this.invalidate(
        'status',
        'Offline payments cannot have status "initiated"'
      );
    }

    if (
      this.status === 'completed' &&
      (!this.verification ||
        !this.verification.verifiedBy ||
        !this.verification.verificationDate)
    ) {
      this.invalidate(
        'verification.verifiedBy',
        'Offline payment completion requires Treasurer verification details'
      );
    }

    if (
      this.status === 'rejected' &&
      (!this.verification || !this.verification.rejectionReason)
    ) {
      this.invalidate(
        'verification.rejectionReason',
        'Rejection reason is required when rejecting an offline payment'
      );
    }
  }
});

// Gateway identifiers are write-once from the application service. The
// service sets the explicit local flag while attaching an order or payment
// returned by Razorpay; arbitrary document/query mutation is rejected.
paymentSchema.pre('save', function () {
  if (
    !this.isNew &&
    (this.isModified('gatewayOrderId') ||
      this.isModified('gatewayPaymentId')) &&
    !(this.$locals && this.$locals.allowGatewayUpdate === true)
  ) {
    throw new Error('Gateway identifiers may only be updated by the payment service');
  }
});

// Protect immutable fields across save() and query update operations
protectImmutableFields(paymentSchema, IMMUTABLE_PAYMENT_FIELDS, 'Payment');

// Prevent query-update bypasses for verification & gateway completion rules
for (const hook of ['findOneAndUpdate', 'updateOne', 'updateMany']) {
  paymentSchema.pre(hook, function () {
    const update = this.getUpdate();
    const filter = this.getFilter ? this.getFilter() : {};
    const { paths } = extractUpdatePaths(update);

    const touchesSensitiveWorkflow = paths.some(
      (p) =>
        p === 'status' ||
        p === 'verification' ||
        p.startsWith('verification.') ||
        p === 'gatewayOrderId' ||
        p === 'gatewayPaymentId' ||
        p === 'transactionReference'
    );

    if (!touchesSensitiveWorkflow) {
      return;
    }

    if (
      paths.some((path) =>
        ['gatewayOrderId', 'gatewayPaymentId'].some(
          (field) => path === field || path.startsWith(`${field}.`)
        )
      )
    ) {
      throw new Error('Gateway identifiers must be updated through the payment service');
    }

    if (hook === 'updateMany') {
      throw new Error(
        'Bulk payment status or verification updates via updateMany are not permitted'
      );
    }

    const statusUpdate = getUpdateFieldValue(update, 'status');
    const verifiedByUpdate = getUpdateFieldValue(
      update,
      'verification.verifiedBy'
    );
    const verificationDateUpdate = getUpdateFieldValue(
      update,
      'verification.verificationDate'
    );
    const rejectionReasonUpdate = getUpdateFieldValue(
      update,
      'verification.rejectionReason'
    );
    const verificationObjUpdate = getUpdateFieldValue(update, 'verification');
    const gatewayOrderUpdate = getUpdateFieldValue(update, 'gatewayOrderId');
    const gatewayPaymentUpdate = getUpdateFieldValue(
      update,
      'gatewayPaymentId'
    );

    const setsVerificationData =
      (verifiedByUpdate.present && Boolean(verifiedByUpdate.value)) ||
      (verificationDateUpdate.present &&
        Boolean(verificationDateUpdate.value)) ||
      (rejectionReasonUpdate.present && Boolean(rejectionReasonUpdate.value)) ||
      (verificationObjUpdate.present &&
        Boolean(verificationObjUpdate.value) &&
        typeof verificationObjUpdate.value === 'object' &&
        Object.values(verificationObjUpdate.value).some(Boolean));

    const setsOfflineStatus =
      statusUpdate.present &&
      (statusUpdate.value === 'pending_verification' ||
        statusUpdate.value === 'rejected');

    if (setsVerificationData || setsOfflineStatus) {
      if (filter.paymentMethod === 'online') {
        throw new Error(
          'Online payments cannot receive manual verification fields or offline statuses'
        );
      }
      if (filter.paymentMethod !== 'offline') {
        throw new Error(
          'Manual payment verification updates must explicitly filter paymentMethod: "offline"'
        );
      }
    }

    if (statusUpdate.present && statusUpdate.value === 'completed') {
      const hasManualApprover =
        verifiedByUpdate.present && Boolean(verifiedByUpdate.value);

      if (hasManualApprover) {
        if (filter.paymentMethod !== 'offline') {
          throw new Error(
            'Manual Treasurer completion is only valid when filtering paymentMethod: "offline"'
          );
        }
        if (
          !verificationDateUpdate.present ||
          !verificationDateUpdate.value
        ) {
          throw new Error(
            'Offline payment completion requires verification.verificationDate'
          );
        }
      } else {
        if (filter.paymentMethod === 'offline') {
          throw new Error(
            'Offline payments cannot be completed without Treasurer verification details'
          );
        }
        if (filter.paymentMethod !== 'online') {
          throw new Error(
            'Online payment completion updates must explicitly filter paymentMethod: "online"'
          );
        }
        const hasOrderId =
          (gatewayOrderUpdate.present && Boolean(gatewayOrderUpdate.value)) ||
          Boolean(filter.gatewayOrderId);
        const hasPaymentId =
          (gatewayPaymentUpdate.present &&
            Boolean(gatewayPaymentUpdate.value)) ||
          Boolean(filter.gatewayPaymentId);

        if (!hasOrderId || !hasPaymentId) {
          throw new Error(
            'Online payment completion requires gatewayOrderId and gatewayPaymentId'
          );
        }
      }
    }

    if (statusUpdate.present && statusUpdate.value === 'rejected') {
      if (
        !rejectionReasonUpdate.present ||
        !rejectionReasonUpdate.value
      ) {
        throw new Error(
          'Rejecting a payment requires verification.rejectionReason'
        );
      }
    }
  });
}

const Payment = mongoose.model('Payment', paymentSchema);
Payment.OFFLINE_MODES = OFFLINE_MODES;
Payment.IMMUTABLE_FIELDS = IMMUTABLE_PAYMENT_FIELDS;

module.exports = Payment;
