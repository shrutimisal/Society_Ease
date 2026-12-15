const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const { hashPassword, verifyPassword } = require('../../utils/password');
const { signAccessToken } = require('../../utils/jwt');
const User = require('../users/user.model');
const Society = require('../societies/society.model');
const Flat = require('../flats/flat.model');
const Shop = require('../shops/shop.model');
const ShopProfile = require('../shops/shopProfile.model');
const Membership = require('../memberships/membership.model');
const AuditLog = require('../audit/auditLog.model');
const { toUserDTO } = require('./auth.dto');
const { toMembershipDTO } = require('../societies/society.dto');
const { normalizeMembershipRoles } = require('../memberships/membership.roles');
const { revokeToken } = require('./tokenBlacklist.service');
const ResidentProfile = require('../residentProfiles/residentProfile.model');
const { activationCodesMatch } = require('../societies/activationCode.utils');

const withSession = (query, session) =>
  session && typeof query?.session === 'function' ? query.session(session) : query;

const registerUser = async (input) => {
  if (process.env.RESIDENT_ONBOARDING_ENABLED !== 'true') {
    throw new AppError(
      'Resident onboarding is disabled until its database migration is approved and applied',
      503
    );
  }
  return registerResidentUser(input);
};

const registerShopOwnerUser = async ({ profile, activationCode, password }) => {
  const invalidActivation = () =>
    new AppError('Username or society activation code is invalid', 401);

  if (
    !profile ||
    profile.status !== 'eligible' ||
    profile.user ||
    !profile.society ||
    !Array.isArray(profile.shops) ||
    profile.shops.length === 0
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
        !activationCodesMatch(activationCode, activeSociety.activationCodeHash)
      ) {
        throw invalidActivation();
      }

      const suspendedMembership = await withSession(
        Membership.findOne({
          society: profile.society,
          shops: { $in: profile.shops },
          status: 'suspended',
        }),
        session
      );
      if (suspendedMembership) {
        throw new AppError('Suspended membership cannot be used to activate', 403);
      }

      const shops = await Shop.find({
        _id: { $in: profile.shops },
        society: profile.society,
      }).session(session);
      if (shops.length !== profile.shops.length) {
        throw invalidActivation();
      }

      const [createdUser] = await User.create(
        [
          {
            fullName: profile.ownerName,
            email: profile.contactEmail || undefined,
            phone: profile.contactPhone || undefined,
            username: profile.username,
            passwordHash,
          },
        ],
        { session }
      );
      user = createdUser;

      const claimedProfile = await ShopProfile.findOneAndUpdate(
        {
          _id: profile._id,
          society: profile.society,
          username: profile.username,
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
        profile.assignedMembershipRole || 'shop_owner';
      const assignedRoles = normalizeMembershipRoles(assignedMembershipRole, [
        'shop_owner',
        assignedMembershipRole,
      ]);

      const createdMembership = new Membership({
        user: createdUser._id,
        society: profile.society,
        flat: null,
        shops: profile.shops,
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
            action: 'SHOP_OWNER_ACCOUNT_ACTIVATED',
            entityType: 'User',
            entityId: createdUser._id,
            metadata: {
              profileId: String(profile._id),
              membershipId: String(createdMembership._id),
              shopIds: profile.shops.map((id) => String(id)),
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
    .populate('flat')
    .populate('shops');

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

const registerResidentUser = async ({ username, activationCode, password }) => {
  const invalidActivation = () =>
    new AppError(
      'Username or society activation code is invalid',
      401
    );

  const profile = await ResidentProfile.findOne({ username });

  if (!profile) {
    const shopProfile = await ShopProfile.findOne({ username });
    if (shopProfile) {
      return registerShopOwnerUser({
        profile: shopProfile,
        activationCode,
        password,
      });
    }
    throw invalidActivation();
  }

  if (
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
        !activationCodesMatch(
          activationCode,
          activeSociety.activationCodeHash
        )
      ) {
        throw invalidActivation();
      }

      const suspendedMembership = await withSession(
        Membership.findOne({
          society: profile.society,
          flat: profile.flat,
          status: 'suspended',
        }),
        session
      );
      if (suspendedMembership) {
        throw new AppError('Suspended membership cannot be used to activate', 403);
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
    .populate('flat')
    .populate('shops');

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
    .populate('flat')
    .populate('shops');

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
    .populate('flat')
    .populate('shops');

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
