const {
  validateRegisterInput,
  validateLoginInput,
} = require('./auth.validation');
const authService = require('./auth.service');

const register = async (req, res, next) => {
  try {
    const input = validateRegisterInput(req.body);
    const result = await authService.registerUser(input);

    res.status(201).json({
      success: true,
      message: 'Registration successful',
      data: result,
    });
  } catch (error) {
    next(error);
  }
};

const login = async (req, res, next) => {
  try {
    const input = validateLoginInput(req.body);
    const result = await authService.loginUser(input);

    res.status(200).json({
      success: true,
      message: 'Login successful',
      data: result,
    });
  } catch (error) {
    next(error);
  }
};

const logout = async (req, res, next) => {
  try {
    authService.logoutUser(req.auth);

    res.status(200).json({
      success: true,
      message: 'Logged out successfully',
    });
  } catch (error) {
    next(error);
  }
};

const getMe = async (req, res, next) => {
  try {
    const result = await authService.getCurrentUserProfile(req.user);

    res.status(200).json({
      success: true,
      data: result,
    });
  } catch (error) {
    next(error);
  }
};

module.exports = {
  register,
  login,
  logout,
  getMe,
};
