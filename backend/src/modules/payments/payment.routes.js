const express = require('express');
const { handleRazorpayWebhook } = require('./razorpay.webhook.controller');

const router = express.Router();

router.post('/razorpay', handleRazorpayWebhook);

module.exports = router;
