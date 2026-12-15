const mongoose = require('mongoose');

const paymentWebhookEventSchema = new mongoose.Schema(
  {
    provider: {
      type: String,
      enum: ['razorpay'],
      default: 'razorpay',
      immutable: true,
    },
    eventId: {
      type: String,
      required: true,
      trim: true,
      immutable: true,
    },
    eventType: {
      type: String,
      required: true,
      trim: true,
      immutable: true,
    },
    gatewayOrderId: {
      type: String,
      default: null,
      trim: true,
      immutable: true,
    },
    gatewayPaymentId: {
      type: String,
      default: null,
      trim: true,
      immutable: true,
    },
    payloadHash: {
      type: String,
      required: true,
      immutable: true,
    },
    status: {
      type: String,
      enum: ['processing', 'completed', 'failed'],
      default: 'processing',
    },
    processingStartedAt: {
      type: Date,
      default: Date.now,
    },
    processingToken: {
      type: String,
      default: null,
      trim: true,
    },
    attemptCount: {
      type: Number,
      default: 1,
      min: 1,
    },
    failureMessage: {
      type: String,
      default: null,
      trim: true,
    },
    processedAt: {
      type: Date,
      default: null,
    },
  },
  { timestamps: true }
);

paymentWebhookEventSchema.index(
  { provider: 1, eventId: 1 },
  { unique: true, name: 'payment_webhook_event_unique' }
);
paymentWebhookEventSchema.index({ status: 1, createdAt: 1 });
paymentWebhookEventSchema.index({ status: 1, processingStartedAt: 1 });

module.exports = mongoose.model('PaymentWebhookEvent', paymentWebhookEventSchema);
