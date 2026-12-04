const AppError = require('../../utils/appError');
const { hashPassword, verifyPassword } = require('../../utils/password');
const { signAccessToken, verifyJwtToken } = require('../../utils/jwt');
const User = require('../users/user.model');
const Society = require('../societies/society.model');
const Flat = require('../flats/flat.model');
const Membership = require('../memberships/membership.model');
const AuditLog = require('../audit/auditLog.model');
const { toUserDTO } = require('./auth.dto');
const { toMembershipDTO } = require('../societies/society.dto');
const { revokeToken } = require('./tokenBlacklist.service');

const resolveRegistrationSocietyContext = async ({
  email,
  societyId,
  flatId,
  invitationToken,
}) => {
  if (invitationToken) {
    const decoded = verifyJwtToken(invitationToken, 'society_invitation');
    if (decoded.email !== email) {
      throw new AppError(
        'Invitation token email does not match registration email',
        403
      );
    }

    const society = await Society.findById(decoded.societyId);
    if (!society || !society.isActive) {
      throw new AppError('Invited society not found or inactive', 404);
    }

    if (decoded.flatId) {
      const flat = await Flat.findOne({
        _id: decoded.flatId,
        society: decoded.societyId,
      });
      if (!flat) {
        throw new AppError('Invited flat does not belong to society', 404);
      }
    }

    return {
      mode: 'invitation',
      societyId: String(society._id),
      flatId: decoded.flatId || null,
      role: decoded.role,
      invitedBy: decoded.invitedBy,
    };
  }

  if (!societyId) {
    return null;
  }

  const society = await Society.findById(societyId);
  if (!society || !society.isActive) {
    throw new AppError('Society not found or inactive', 404);
  }

  if (flatId) {
    const flat = await Flat.findOne({ _id: flatId, society: societyId });
    if (!flat) {
      throw new AppError('Flat not found in the specified society', 404);
    }
  }

  return {
    mode: 'self_signup',
    societyId: String(society._id),
    flatId: flatId || null,
  };
};

const registerUser = async ({
  fullName,
  email,
  phone,
  password,
  societyId,
  flatId,
  invitationToken,
}) => {
  const existingUser = await User.findOne({ email });
  if (existingUser) {
    throw new AppError('An account with this email already exists', 409);
  }

  const societyContext = await resolveRegistrationSocietyContext({
    email,
    societyId,
    flatId,
    invitationToken,
  });

  const passwordHash = await hashPassword(password);

  let user;
  try {
    user = await User.create({
      fullName,
      email,
      phone,
      passwordHash,
    });
  } catch (error) {
    if (error && error.code === 11000) {
      throw new AppError('An account with this email already exists', 409);
    }
    throw error;
  }

  let membership = null;
  if (societyContext) {
    if (societyContext.mode === 'invitation') {
      membership = await Membership.create({
        user: user._id,
        society: societyContext.societyId,
        flat: societyContext.flatId,
        role: societyContext.role,
        status: 'invited',
        invitedBy: societyContext.invitedBy,
      });
    } else {
      const selfMembership = Membership.createSelfSignup({
        user: user._id,
        society: societyContext.societyId,
        flat: societyContext.flatId,
      });
      membership = await selfMembership.save();
    }

    await AuditLog.create({
      society: societyContext.societyId,
      actor: user._id,
      action: 'USER_REGISTERED',
      entityType: 'User',
      entityId: user._id,
      metadata: {
        registrationMode: societyContext.mode,
        membershipStatus: membership.status,
      },
    });
  }

  const { token, expiresIn } = signAccessToken(user._id);

  return {
    accessToken: token,
    tokenType: 'Bearer',
    expiresIn,
    user: toUserDTO(user),
    membership: membership ? toMembershipDTO(membership) : null,
  };
};

const loginUser = async ({ email, password }) => {
  // Explicitly avoid .lean() so passwordHash never leaks through raw plain objects
  const user = await User.findOne({ email }).select('+passwordHash');

  const isValidPassword = await verifyPassword(
    password,
    user ? user.passwordHash : null
  );

  if (!user || !isValidPassword) {
    throw new AppError('Invalid email or password', 401);
  }

  if (!user.isActive) {
    throw new AppError('User account is deactivated', 403);
  }

  const memberships = await Membership.find({ user: user._id })
    .populate('society')
    .populate('flat');

  const { token, expiresIn } = signAccessToken(user._id);

  return {
    accessToken: token,
    tokenType: 'Bearer',
    expiresIn,
    user: toUserDTO(user),
    memberships: memberships.map(toMembershipDTO),
  };
};

const logoutUser = ({ jti, exp }) => {
  revokeToken(jti, exp);
};

const getCurrentUserProfile = async (userDTO) => {
  const memberships = await Membership.find({ user: userDTO.id })
    .populate('society')
    .populate('flat');

  return {
    user: userDTO,
    memberships: memberships.map(toMembershipDTO),
  };
};

module.exports = {
  registerUser,
  loginUser,
  logoutUser,
  getCurrentUserProfile,
};
