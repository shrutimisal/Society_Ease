const mongoose = require('mongoose');

const flatSchema = new mongoose.Schema(
  {
    society: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Society',
      required: [true, 'Society reference is required'],
      immutable: true,
    },
    wing: {
      type: String,
      required: [true, 'Wing is required'],
      trim: true,
    },
    flatNumber: {
      type: String,
      required: [true, 'Flat number is required'],
      trim: true,
    },
    floor: {
      type: Number,
      default: null,
    },
    areaSqFt: {
      type: Number,
      required: [true, 'Flat area is required for maintenance billing'],
      min: [0.01, 'Flat area must be positive'],
    },
    flatType: {
      type: String,
      trim: true,
      default: null,
    },
    parkingNumber: {
      type: String,
      trim: true,
      default: null,
    },
    parkingDetails: {
      type: String,
      trim: true,
      default: null,
    },
    maintenanceRateOverride: {
      type: Number,
      min: [0, 'Maintenance rate override cannot be negative'],
      default: null,
    },
    parkingChargeOverride: {
      type: Number,
      min: [0, 'Parking charge override cannot be negative'],
      default: null,
    },
  },
  {
    timestamps: true,
  }
);

// Compound unique index on society + wing + flatNumber
flatSchema.index({ society: 1, wing: 1, flatNumber: 1 }, { unique: true });

const Flat = mongoose.model('Flat', flatSchema);

module.exports = Flat;
