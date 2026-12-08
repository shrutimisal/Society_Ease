const crypto = require('crypto');
const AppError = require('../../utils/appError');
const RazorpayGateway = require('./razorpay.service');
const financeService = require('../finance/finance.service');
const PaymentWebhookEvent = require('./paymentWebhookEvent.model');

const handleRazorpayWebhook = async (req, res, next) => {
  try {
    if (!Buffer.isBuffer(req.body)) {
      throw new AppError('Razorpay webhook raw body is required', 400);
    }
    const signature = req.get('X-Razorpay-Signature');
    if (!signature || !RazorpayGateway.verifyWebhookSignature({ rawBody: req.body, signature })) {
      throw new AppError('Invalid Razorpay webhook signature', 400);
    }

    let payload;
    try {
      payload = JSON.parse(req.body.toString('utf8'));
    } catch {
      throw new AppError('Invalid Razorpay webhook payload', 400);
    }
    const eventId = String(req.get('x-razorpay-event-id') || '').trim();
    const eventType = typeof payload.event === 'string' ? payload.event.trim() : '';
    if (!eventId || eventId.length > 256 || !eventType) {
      throw new AppError('Razorpay webhook event identity is missing', 400);
    }

    const paymentEntity = payload?.payload?.payment?.entity;
    const orderEntity = payload?.payload?.order?.entity;
    const claimed = await financeService.claimWebhookEvent({
      eventId,
      eventType,
      gatewayOrderId: paymentEntity?.order_id || orderEntity?.id || null,
      gatewayPaymentId: paymentEntity?.id || null,
      payloadHash: crypto.createHash('sha256').update(req.body).digest('hex'),
    });
    if (!claimed.event) {
      throw new AppError('Razorpay webhook could not be durably accepted', 503);
    }
    if (claimed.duplicate) {
      if (claimed.event.status === 'completed' || claimed.event.status === 'processing') {
        return res.status(200).json({ success: true, data: { accepted: true, duplicate: true } });
      }
      const reclaimed = await PaymentWebhookEvent.findOneAndUpdate(
        { _id: claimed.event._id, status: 'failed' },
        { $set: { status: 'processing', failureMessage: null } },
        { new: true }
      );
      if (!reclaimed) {
        return res.status(200).json({ success: true, data: { accepted: true, duplicate: true } });
      }
    }

    try {
      await financeService.processRazorpayWebhook({
        eventType,
        payload: payload.payload || {},
      });
      await financeService.markWebhookEvent({ eventId, status: 'completed' });
    } catch (error) {
      await financeService.markWebhookEvent({
        eventId,
        status: 'failed',
        failureMessage: 'Gateway event processing failed',
      }).catch(() => {});
      return res.status(503).json({
        success: false,
        message: 'Razorpay webhook processing will be retried',
      });
    }

    return res.status(200).json({ success: true, data: { accepted: true } });
  } catch (error) {
    next(error);
  }
};

module.exports = { handleRazorpayWebhook };
