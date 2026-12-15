const mongoose = require('mongoose');
const { protectImmutableFields } = require('../../utils/schemaGuards');

const shopProfileSchema = new mongoose.Schema(
  {
    society: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Society',
      required: true,
      immutable: true,
    },
    shops: {
      type: [
        {
          type: mongoose.Schema.Types.ObjectId,
          ref: 'Shop',
        },
      ],
      required: true,
      validate: {
        validator: (value) => Array.isArray(value) && value.length > 0,
        message: 'At least one shop reference is required',
      },
    },
    username: {
      type: String,
      required: true,
      uppercase: true,
      trim: true,
      match: [/^[A-Z0-9]+(?:-[A-Z0-9]+)*$/, 'Username has an invalid format'],
    },
    assignedMembershipRole: {
      type: String,
      enum: ['shop_owner', 'treasurer', 'secretary'],
      default: 'shop_owner',
      required: true,
    },
    ownerName: {
      type: String,
      required: true,
      trim: true,
      maxlength: 100,
    },
    contactEmail: {
      type: String,
      lowercase: true,
      trim: true,
      default: undefined,
    },
    contactPhone: {
      type: String,
      trim: true,
      default: undefined,
    },
    user: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      default: null,
    },
    status: {
      type: String,
      enum: ['eligible', 'active', 'suspended'],
      default: 'eligible',
    },
    activatedAt: {
      type: Date,
      default: null,
    },
  },
  { timestamps: true }
);

shopProfileSchema.pre('validate', function deduplicateShops() {
  if (Array.isArray(this.shops)) {
    const seen = new Set();
    this.shops = this.shops.filter((shopId) => {
      if (!shopId) return false;
      const key = String(shopId);
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    });
  }
});

shopProfileSchema.index(
  { society: 1, shops: 1 },
  {
    unique: true,
    partialFilterExpression: { shops: { $type: 'objectId' } },
    name: 'one_shop_profile_per_shop',
  }
);
shopProfileSchema.index({ username: 1 }, { unique: true });
shopProfileSchema.index(
  { user: 1 },
  { unique: true, partialFilterExpression: { user: { $type: 'objectId' } } }
);
shopProfileSchema.index({ society: 1, status: 1, username: 1 });
protectImmutableFields(shopProfileSchema, ['society'], 'ShopProfile');

const ShopProfile = mongoose.model('ShopProfile', shopProfileSchema);

module.exports = ShopProfile;
