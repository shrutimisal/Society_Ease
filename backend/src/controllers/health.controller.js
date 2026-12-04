const mongoose = require('mongoose');

/**
 * Health check controller
 * Inspects API status and MongoDB connection readiness
 */
const getHealth = (req, res) => {
  // Mongoose readyState values:
  // 0: disconnected, 1: connected, 2: connecting, 3: disconnecting
  const readyState = mongoose.connection.readyState;
  const isConnected = readyState === 1;

  const readyStateMap = {
    0: 'disconnected',
    1: 'connected',
    2: 'connecting',
    3: 'disconnecting',
  };

  const dbStatus = readyStateMap[readyState] || 'unknown';

  const healthData = {
    success: isConnected,
    status: isConnected ? 'ok' : 'degraded',
    timestamp: new Date().toISOString(),
    uptime: Math.floor(process.uptime()),
    database: {
      status: dbStatus,
    },
  };

  if (!isConnected) {
    return res.status(503).json(healthData);
  }

  return res.status(200).json(healthData);
};

module.exports = {
  getHealth,
};
