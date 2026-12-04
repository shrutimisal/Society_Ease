const mongoose = require('mongoose');

const maintenanceConfigSchema = new mongoose.Schema(
  {
    maintenancePerSqFt: { type: Number, min: 0, default: 0 },
    parkingPerSlot: { type: Number, min: 0, default: 0 },
    waterPerSqFt: { type: Number, min: 0, default: 0 },
    sinkingFundPerSqFt: { type: Number, min: 0, default: 0 },
    repairFundPerSqFt: { type: Number, min: 0, default: 0 },
    otherPerFlat: { type: Number, min: 0, default: 0 },
    dueDay: { type: Number, min: 1, max: 28, default: 10 },
  },
  { _id: false }
);

const societySchema = new mongoose.Schema(
  {
    name: {
      type: String,
      required: [true, 'Society name is required'],
      trim: true,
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
    maintenanceConfig: {
      type: maintenanceConfigSchema,
      default: () => ({}),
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

const Society = mongoose.model('Society', societySchema);

module.exports = Society;
