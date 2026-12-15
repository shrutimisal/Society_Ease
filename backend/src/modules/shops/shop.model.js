const mongoose = require('mongoose');
const { protectImmutableFields } = require('../../utils/schemaGuards');

const shopSchema = new mongoose.Schema(
  {
    society: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Society',
      required: [true, 'Society reference is required'],
      immutable: true,
    },
    shopNumber: {
      type: String,
      required: [true, 'Shop number is required'],
      trim: true,
      maxlength: [30, 'Shop number must be at most 30 characters'],
    },
    shopName: {
      type: String,
      required: [true, 'Shop name is required'],
      trim: true,
      maxlength: [100, 'Shop name must be at most 100 characters'],
    },
    isActive: {
      type: Boolean,
      default: true,
    },
  },
  {
    timestamps: true,
  }
);

shopSchema.index({ society: 1, shopNumber: 1 }, { unique: true });
shopSchema.index({ society: 1, isActive: 1, shopNumber: 1 });

protectImmutableFields(shopSchema, ['society'], 'Shop');

const Shop = mongoose.model('Shop', shopSchema);

module.exports = Shop;
