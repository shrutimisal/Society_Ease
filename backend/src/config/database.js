const mongoose = require('mongoose');

const connectDB = async ({
  exitOnFailure = true,
  autoIndex = process.env.NODE_ENV !== 'production',
  serverSelectionTimeoutMS = 10000,
} = {}) => {
  const mongoUri = process.env.MONGODB_URI;

  if (!mongoUri || !mongoUri.trim()) {
    const err = new Error('MONGODB_URI environment variable is not configured');
    console.error('MongoDB Connection Failed:', err.message);
    if (exitOnFailure) {
      process.exit(1);
    }
    throw err;
  }

  try {
    const connection = await mongoose.connect(mongoUri, {
      autoIndex,
      serverSelectionTimeoutMS,
      socketTimeoutMS: 45000,
    });

    console.log(`MongoDB Connected: ${connection.connection.host}`);
    return connection;
  } catch (error) {
    console.error('MongoDB Connection Failed:', error.message);
    if (exitOnFailure) {
      process.exit(1);
    }
    throw error;
  }
};

module.exports = connectDB;
