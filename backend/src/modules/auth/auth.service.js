const mongoose = require('mongoose');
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
const { normalizeMembershipRoles } = require('../memberships/membership.roles');
const { revokeToken } = require('./tokenBlacklist.service');
const ResidentProfile = require('../residentProfiles/residentProfile.model');
const { invitationCodesMatch } = require('../invitations/invitation.utils');

const resolveRegistrationSocietyContext = async ({ email, invitationToken }) => {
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
};

const registerUser = async (input) => {
  if (input.mode === 'resident') {
    if (process.env.RESIDENT_ONBOARDING_ENABLED !== 'true') {
      throw new AppError(
        'Resident onboarding is disabled until its database migration is approved and applied',
        503
      );
    }
    return registerResidentUser(input);
  }
  const { fullName, email, phone, password, invitationToken } = input;

  const existingUser = await User.findOne({ email });
  if (existingUser) {
    throw new AppError('An account with this email already exists', 409);
  }

  const societyContext = await resolveRegistrationSocietyContext({
    email,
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

  const membership = await Membership.create({
    user: user._id,
    society: societyContext.societyId,
    flat: societyContext.flatId,
    role: societyContext.role,
    status: 'invited',
    invitedBy: societyContext.invitedBy,
  });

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

  const { token, expiresIn } = signAccessToken(user._id);

  return {
    accessToken: token,
    tokenType: 'Bearer',
    expiresIn,
    user: toUserDTO(user),
    membership: membership ? toMembershipDTO(membership) : null,
  };
};

const registerResidentUser = async ({ username, invitationCode, password }) => {
  const invalidActivation = () =>
    new AppError(
      'Username or society activation code is invalid',
      401
    );

  const profile = await ResidentProfile.findOne({ username });

  if (
    !profile ||
    profile.status !== 'eligible' ||
    profile.user ||
    !profile.society ||
    !profile.flat
  ) {
    throw invalidActivation();
  }

  const passwordHash = await hashPassword(password);
  const session = await mongoose.startSession();

  let user;
  let membershipId;
  let activationTime;

  try {
    await session.withTransaction(async () => {
      activationTime = new Date();

      const activeSociety = await Society.findOne({
        _id: profile.society,
        isActive: true,
      })
        .select('+activationCodeHash')
        .session(session);

      if (
        !activeSociety ||
        !activeSociety.activationCodeEnabled ||
        !invitationCodesMatch(
          invitationCode,
          activeSociety.activationCodeHash
        )
      ) {
        throw invalidActivation();
      }

      const flat = await Flat.findOne({
        _id: profile.flat,
        society: profile.society,
      }).session(session);

      if (!flat) throw invalidActivation();

      const [createdUser] = await User.create(
        [
          {
            fullName: profile.residentName,
            email: profile.contactEmail || undefined,
            phone: profile.contactPhone || undefined,
            username: profile.username,
            passwordHash,
          },
        ],
        { session }
      );

      user = createdUser;

      const claimedProfile = await ResidentProfile.findOneAndUpdate(
        {
          _id: profile._id,
          society: profile.society,
          flat: profile.flat,
          username,
          status: 'eligible',
          user: null,
        },
        {
          $set: {
            status: 'active',
            activatedAt: activationTime,
            user: createdUser._id,
          },
        },
        { new: true, runValidators: true, session }
      );

      if (!claimedProfile) throw invalidActivation();

      const assignedMembershipRole =
        profile.assignedMembershipRole || 'resident';

      const assignedRoles = normalizeMembershipRoles(
        assignedMembershipRole,
        [assignedMembershipRole]
      );

      const createdMembership = new Membership({
        user: createdUser._id,
        society: profile.society,
        flat: profile.flat,
        role: assignedMembershipRole,
        roles: assignedRoles,
        status: 'active',
        activatedAt: activationTime,
      });

      createdMembership.$locals.authorizedOperation = true;
      await createdMembership.save({ session });
      membershipId = createdMembership._id;

      await AuditLog.create(
        [
          {
            society: profile.society,
            actor: createdUser._id,
            action: 'RESIDENT_ACCOUNT_ACTIVATED',
            entityType: 'User',
            entityId: createdUser._id,
            metadata: {
              profileId: String(profile._id),
              membershipId: String(createdMembership._id),
              activationMode: 'society_code',
              assignedMembershipRole,
              roles: assignedRoles,
            },
          },
        ],
        { session }
      );
    });
  } catch (error) {
    if (error && error.code === 11000) {
      throw invalidActivation();
    }
    throw error;
  } finally {
    await session.endSession();
  }

  const membership = await Membership.findById(membershipId)
    .populate('society')
    .populate('flat');

  if (!membership) {
    throw new AppError('Activated membership could not be loaded', 500);
  }

  const { token, expiresIn } = signAccessToken(user._id);
  const membershipDTO = toMembershipDTO(membership);

  return {
    accessToken: token,
    tokenType: 'Bearer',
    expiresIn,
    user: toUserDTO(user),
    membership: membershipDTO,
    memberships: [membershipDTO],
  };
};


const loginUser = async ({ email, username, password }) => {
  // Explicitly avoid .lean() so passwordHash never leaks through raw plain objects
  const user = await User.findOne(username ? { username } : { email }).select(
    '+passwordHash'
  );

  const isValidPassword = await verifyPassword(
    password,
    user ? user.passwordHash : null
  );

  if (!user || !isValidPassword) {
    throw new AppError(
      username ? 'Invalid username or password' : 'Invalid email or password',
      401
    );
  }

  if (!user.isActive) {
    throw new AppError('User account is deactivated', 403);
  }

  const memberships = await Membership.find({ user: user._id })
    .populate('society')
    .populate('flat');

  const activeMemberships = [];
  for (const membership of memberships) {
    if (membership.status !== 'active') continue;
    let society = membership.society;
    if (society && society.isActive === undefined) {
      society = await Society.findById(society._id || society);
    }
    if (society?.isActive) activeMemberships.push(membership);
  }
  if (user.username && activeMemberships.length === 0) {
    if (memberships.some((membership) => membership.status === 'suspended')) {
      throw new AppError('Society membership is suspended', 403);
    }
    if (memberships.some((membership) => membership.status === 'active')) {
      throw new AppError('Society access is inactive', 403);
    }
    throw new AppError('This account is not activated', 403);
  }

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
