const mongoose = require('mongoose');
const {
  enforceAppendOnly,
  findSensitiveMetadataKey,
} = require('../../utils/schemaGuards');

const AUDIT_ENTITY_TYPES = Object.freeze([
  'Society',
  'User',
  'Flat',
  'Shop',
  'Membership',
  'Bill',
  'Payment',
  'Receipt',
  'ResidentProfile',
  'ShopProfile',
]);

const AUDIT_ACTIONS = Object.freeze([
  'SOCIETY_CREATED',
  'SOCIETY_UPDATED',
  'FLAT_CREATED',
  'FLAT_UPDATED',
  'SHOP_CREATED',
  'SHOP_UPDATED',
  'USER_REGISTERED',
  'USER_LOGIN',
  'USER_STATUS_CHANGED',
  'MEMBERSHIP_ACTIVATED',
  'MEMBERSHIP_ROLE_CHANGED',
  'MEMBERSHIP_SUSPENDED',
  'RESIDENT_PROFILE_CREATED',
  'RESIDENT_USERNAME_CHANGED',
  'SHOP_PROFILE_CREATED',
  'SHOP_OWNER_ACCOUNT_ACTIVATED',
  'RESIDENT_ACCOUNT_ACTIVATED',
  'BILL_GENERATED',
  'SHOP_BILL_GENERATED',
  'BILL_MARKED_OVERDUE',
  'BILL_MARKED_PAID',
  'FINANCIAL_CONFIG_UPDATED',
  'SHOP_FINANCIAL_CONFIG_UPDATED',
  'PAYMENT_INITIATED',
  'PAYMENT_OFFLINE_SUBMITTED',
  'PAYMENT_VERIFIED',
  'PAYMENT_REJECTED',
  'PAYMENT_COMPLETED',
  'PAYMENT_FAILED',
  'RECEIPT_ISSUED',
]);

const auditLogSchema = new mongoose.Schema(
  {
    society: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Society',
      required: [true, 'Society reference is required'],
      immutable: true,
    },
    actor: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: [true, 'Actor user reference is required'],
      immutable: true,
    },
    action: {
      type: String,
      required: [true, 'Action is required'],
      trim: true,
      enum: {
        values: AUDIT_ACTIONS,
        message: '{VALUE} is not a valid audit action',
      },
      immutable: true,
    },
    entityType: {
      type: String,
      required: [true, 'Entity type is required'],
      trim: true,
      enum: {
        values: AUDIT_ENTITY_TYPES,
        message: '{VALUE} is not a valid audit entity type',
      },
      immutable: true,
    },
    entityId: {
      type: mongoose.Schema.Types.ObjectId,
      required: [true, 'Entity ID is required'],
      immutable: true,
    },
    metadata: {
      type: mongoose.Schema.Types.Mixed,
      default: () => ({}),
      immutable: true,
      validate: {
        validator: (value) => findSensitiveMetadataKey(value) === null,
        message: (props) => {
          const forbiddenKey = findSensitiveMetadataKey(props.value);
          return `Audit metadata must not contain sensitive credential key "${forbiddenKey}"`;
        },
      },
    },
  },
  {
    timestamps: { createdAt: true, updatedAt: false },
  }
);

// Fast lookups for society audit logs ordered by recency
auditLogSchema.index({ society: 1, createdAt: -1 });

// Filtered audit logs by entityType or actor within a society
auditLogSchema.index({ society: 1, entityType: 1, createdAt: -1 });
auditLogSchema.index({ society: 1, actor: 1, createdAt: -1 });

// Querying audit trails for a specific entity
auditLogSchema.index({ entityType: 1, entityId: 1 });

// Audit logs are strictly append-only
enforceAppendOnly(auditLogSchema, 'AuditLog');

const AuditLog = mongoose.model('AuditLog', auditLogSchema);
AuditLog.ENTITY_TYPES = AUDIT_ENTITY_TYPES;
AuditLog.ACTIONS = AUDIT_ACTIONS;

module.exports = AuditLog;
