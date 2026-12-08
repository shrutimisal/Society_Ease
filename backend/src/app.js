const express = require('express');
const helmet = require('helmet');
const cors = require('cors');

const apiRoutes = require('./routes');
const notFound = require('./middleware/notFound');
const errorHandler = require('./middleware/errorHandler');

const app = express();

// 1. Security Headers with Helmet
app.use(helmet());

// 2. CORS Configuration
const parseAllowedOrigins = () => {
  const envOrigins = process.env.CORS_ORIGIN || process.env.FRONTEND_URL;
  if (!envOrigins) {
    return ['http://localhost:3000', 'http://localhost:5173'];
  }
  return envOrigins
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);
};

const allowedOrigins = parseAllowedOrigins();

const corsOptions = {
  origin: (origin, callback) => {
    // Allow requests with no origin (e.g. native Flutter mobile apps, curl, Postman, server-to-server)
    if (!origin) {
      return callback(null, true);
    }

    // Check against configured allowed origins
    if (allowedOrigins.includes(origin)) {
      return callback(null, true);
    }

    // In development mode, allow localhost and 127.0.0.1 on any port (e.g. Flutter web dynamic ports)
    if (process.env.NODE_ENV !== 'production') {
      const isLocalhost = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin);
      if (isLocalhost) {
        return callback(null, true);
      }
    }

    const error = new Error(`Origin ${origin} is not allowed by CORS`);
    error.statusCode = 403;
    return callback(error);
  },
  credentials: true,
  methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
  allowedHeaders: ['Content-Type', 'Authorization', 'X-Requested-With'],
};

app.use(cors(corsOptions));

// Razorpay signs the exact webhook bytes. This route must be parsed before
// the application-wide JSON parser consumes the body.
app.use(
  '/api/v1/webhooks/razorpay',
  express.raw({ type: 'application/json', limit: '1mb' })
);

// 3. Request Body Parsing with reasonable size limits
app.use(express.json({ limit: '10mb' }));
app.use(express.urlencoded({ extended: true, limit: '10mb' }));

// 4. Root Endpoint (preserved intact)
app.get('/', (req, res) => {
  res.status(200).json({
    success: true,
    message: 'Society Management API is running!',
  });
});

// 5. API v1 Routes
app.use('/api/v1', apiRoutes);

// 6. JSON 404 Handler
app.use(notFound);

// 7. Centralized Error Handling Middleware
app.use(errorHandler);

module.exports = app;
