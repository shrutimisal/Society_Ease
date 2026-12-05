const mongoose = require('mongoose');
const { protectImmutableFields } = require('../../utils/schemaGuards');

const residentProfileSchema = new mongoose.Schema(
  {
    society: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Society',
      required: true,
      immutable: true,
    },
    flat: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Flat',
      required: true,
      immutable: true,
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
      enum: ['resident', 'treasurer', 'secretary'],
      default: 'resident',
      required: true,
    },
    residentName: {
      type: String,
      required: true,
      trim: true,
      maxlength: 100,
    },
    ownerName: {
      type: String,
      trim: true,
      maxlength: 100,
      default: null,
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

residentProfileSchema.index({ society: 1, flat: 1 }, { unique: true });
residentProfileSchema.index({ username: 1 }, { unique: true });
residentProfileSchema.index(
  { user: 1 },
  { unique: true, partialFilterExpression: { user: { $type: 'objectId' } } }
);
residentProfileSchema.index({ society: 1, status: 1, username: 1 });
protectImmutableFields(residentProfileSchema, ['society', 'flat'], 'ResidentProfile');

const ResidentProfile = mongoose.model('ResidentProfile', residentProfileSchema);

module.exports = ResidentProfile;
