const mongoose = require('mongoose');

const invitationSchema = new mongoose.Schema(
  {
    profile: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'ResidentProfile',
      required: true,
      immutable: true,
    },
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
    codeHash: {
      type: String,
      required: true,
      select: false,
      validate: {
        validator: (value) => /^[a-f0-9]{64}$/.test(value),
        message: 'Invitation code hash is invalid',
      },
    },
    expiresAt: {
      type: Date,
      required: true,
    },
    revokedAt: {
      type: Date,
      default: null,
    },
    consumedAt: {
      type: Date,
      default: null,
    },
    issuedBy: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: true,
    },
  },
  { timestamps: true }
);

invitationSchema.index({ profile: 1 }, { unique: true });
invitationSchema.index({ codeHash: 1 }, { unique: true });
invitationSchema.index({ society: 1, expiresAt: 1, revokedAt: 1, consumedAt: 1 });

const Invitation = mongoose.model('Invitation', invitationSchema);

module.exports = Invitation;
