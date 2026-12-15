const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const Society = require('./society.model');
const Flat = require('../flats/flat.model');
const Shop = require('../shops/shop.model');
const ShopProfile = require('../shops/shopProfile.model');
const Membership = require('../memberships/membership.model');
const ResidentProfile = require('../residentProfiles/residentProfile.model');
const AuditLog = require('../audit/auditLog.model');
const {
  toSocietyDTO,
  toFlatDTO,
  toShopDTO,
  toMembershipDTO,
} = require('./society.dto');
const {
  PRIVILEGED_ROLES,
  normalizeMembershipRoles,
} = require('../memberships/membership.roles');

const assertValidMembershipConfiguration = ({
  role,
  roles,
  flatId,
  shopIds,
}) => {
  const resolvedRoles = normalizeMembershipRoles(role, roles);
  const hasResident = resolvedRoles.includes('resident');
  const hasShopOwner = resolvedRoles.includes('shop_owner');
  const hasPrivileged = resolvedRoles.some((entry) =>
    PRIVILEGED_ROLES.includes(entry)
  );
  const hasFlat = Boolean(flatId);
  const hasShops = Array.isArray(shopIds) && shopIds.length > 0;

  if (hasShopOwner && !hasResident && hasFlat) {
    throw new AppError(
      'Shop-only memberships without the resident role cannot retain a flat association',
      400
    );
  }
  if (hasShopOwner && !hasShops) {
    throw new AppError(
      'Memberships with the shop_owner role must be assigned at least one shop',
      400
    );
  }
  if (
    hasResident &&
    !hasFlat &&
    (hasShops || !hasPrivileged || role === 'resident')
  ) {
    throw new AppError(
      hasShops
        ? 'Memberships combining resident and shop ownership must include a residential flat'
        : 'Resident membership requires a valid residential flat',
      400
    );
  }
};

const validateAssignedShops = async ({
  societyId,
  shopIds,
  excludeMembershipId = null,
  ownerUserId = null,
  session = null,
}) => {
  if (!Array.isArray(shopIds) || shopIds.length === 0) return [];
  const uniqueShopIds = [...new Set(shopIds.map((id) => String(id)))];
  const withOptSession = (query) =>
    session && typeof query?.session === 'function' ? query.session(session) : query;

  const shops = await withOptSession(
    Shop.find({
      _id: { $in: uniqueShopIds },
      society: societyId,
    })
  );
  if (shops.length !== uniqueShopIds.length) {
    throw new AppError('One or more shops were not found in this society', 404);
  }
  const existingMembership = await withOptSession(
    Membership.findOne({
      society: societyId,
      shops: { $in: uniqueShopIds },
      ...(excludeMembershipId ? { _id: { $ne: excludeMembershipId } } : {}),
    })
  );
  if (existingMembership) {
    throw new AppError(
      'One or more shops are already assigned to another member in this society',
      409
    );
  }
  const reservedProfile = await withOptSession(
    ShopProfile.findOne({
      society: societyId,
      shops: { $in: uniqueShopIds },
    })
  );
  if (
    reservedProfile &&
    String(reservedProfile.user || '') !== String(ownerUserId || '')
  ) {
    throw new AppError(
      'One or more shops are reserved for a designated shop owner profile',
      409
    );
  }
  return shops;
};

const listUserSocieties = async (userId) => {
  const memberships = await Membership.find({ user: userId })
    .populate('society')
    .populate('flat')
    .populate('shops');
  const resolvedMemberships = await Promise.all(
    memberships.map(async (membership) => {
      let society = membership.society;
      if (society && society.isActive === undefined) {
        society = await Society.findById(society._id || society);
      }
      if (!society || !society.isActive) return null;

      const dto = toMembershipDTO(membership);
      return {
        society: toSocietyDTO(society),
        membership: {
          id: dto.id,
          role: dto.role,
          roles: dto.roles,
          dashboardPermissions: dto.dashboardPermissions,
          status: dto.status,
          flatId: dto.flatId,
          flat: dto.flat || null,
          shopIds: dto.shopIds,
          shops: dto.shops || [],
          activatedAt: dto.activatedAt,
        },
      };
    })
  );
  return resolvedMemberships.filter(Boolean);
};

const listSocietyMembers = async ({ societyId, status, role }) => {
  const filter = { society: societyId };
  if (status) filter.status = status;
  if (role) {
    filter.$or = [{ role }, { roles: role }];
  }

  const memberships = await Membership.find(filter)
    .populate('user')
    .populate('flat')
    .populate('shops')
    .sort({ createdAt: -1 });

  return memberships.map(toMembershipDTO);
};

const updateSocietyMember = async ({
  societyId,
  membershipId,
  adminUserId,
  status,
  role,
  roles,
  flatId,
  shopIds,
}) => {
  if (!mongoose.Types.ObjectId.isValid(membershipId)) {
    throw new AppError('Invalid membershipId format', 400);
  }

  const membership = await Membership.findOne({
    _id: membershipId,
    society: societyId,
  });

  if (!membership) {
    throw new AppError('Membership not found in this society', 404);
  }

  if (
    membership.status === 'suspended' &&
    (status === 'active' ||
      (flatId !== undefined && flatId !== null) ||
      (shopIds !== undefined && shopIds.length > 0))
  ) {
    throw new AppError(
      'Suspended memberships cannot be used to activate or attach units',
      409
    );
  }

  const isTargetSelf = String(membership.user) === String(adminUserId);
  if (isTargetSelf) {
    if (
      status === 'suspended' ||
      (role !== undefined && role !== 'admin') ||
      (roles !== undefined && !roles.includes('admin'))
    ) {
      throw new AppError(
        'Administrators cannot suspend or demote their own membership',
        400
      );
    }
    if (status === 'active') {
      throw new AppError('Users cannot approve their own membership', 403);
    }
  }

  if (flatId !== undefined) {
    const assignedProfile = await ResidentProfile.findOne({
      society: societyId,
      user: membership.user,
    });
    if (
      assignedProfile &&
      String(flatId || '') !== String(assignedProfile.flat)
    ) {
      throw new AppError(
        'The designated resident flat cannot be changed',
        409
      );
    }
    if (flatId !== null) {
      const flat = await Flat.findOne({ _id: flatId, society: societyId });
      if (!flat) {
        throw new AppError('Flat not found in this society', 404);
      }
      const reservedProfile = await ResidentProfile.findOne({
        society: societyId,
        flat: flatId,
      });
      if (
        reservedProfile &&
        String(reservedProfile.user || '') !== String(membership.user)
      ) {
        throw new AppError(
          'This flat is reserved for its designated resident account',
          409
        );
      }
    }
    membership.flat = flatId;
  }

  let populatedShops = null;
  if (shopIds !== undefined) {
    populatedShops = await validateAssignedShops({
      societyId,
      shopIds,
      excludeMembershipId: membership._id,
      ownerUserId: membership.user,
    });
    membership.shops = shopIds;
  }

  const previousRole = membership.role;
  const previousRoles = Array.isArray(membership.roles)
    ? [...membership.roles]
    : [membership.role];
  const previousStatus = membership.status;

  if (role !== undefined) {
    membership.role = role;
    if (role === 'shop_owner') {
      membership.roles = ['shop_owner'];
    } else {
      membership.roles = normalizeMembershipRoles(role, [role]);
    }
  } else if (roles !== undefined) {
    membership.roles = roles;
    if (!roles.includes(membership.role)) {
      membership.role =
        roles.find((assignedRole) =>
          ['treasurer', 'secretary', 'admin'].includes(assignedRole)
        ) || roles[0];
    }
  } else if (shopIds !== undefined) {
    if (shopIds.length > 0) {
      membership.roles = normalizeMembershipRoles(
        membership.role,
        previousRoles
      );
    } else if (previousRoles.includes('shop_owner')) {
      const remaining = previousRoles.filter((entry) => entry !== 'shop_owner');
      if (remaining.length > 0) {
        membership.roles = normalizeMembershipRoles(
          membership.role === 'shop_owner' ? remaining[0] : membership.role,
          remaining
        );
        if (membership.role === 'shop_owner') {
          membership.role = remaining[0];
        }
      }
    }
  }

  const effectiveRoles = normalizeMembershipRoles(
    membership.role,
    membership.roles
  );
  assertValidMembershipConfiguration({
    role: membership.role,
    roles: effectiveRoles,
    flatId: membership.flat,
    shopIds: membership.shops,
  });

  if (status !== undefined) {
    membership.status = status;
    if (status === 'active') {
      membership.approvedBy = adminUserId;
      if (!membership.activatedAt) {
        membership.activatedAt = new Date();
      }
    }
  }

  membership.$locals.authorizedOperation = true;
  await membership.save();

  let action = 'MEMBERSHIP_ROLE_CHANGED';
  if (status === 'active' && previousStatus !== 'active') {
    action = 'MEMBERSHIP_ACTIVATED';
  } else if (status === 'suspended' && previousStatus !== 'suspended') {
    action = 'MEMBERSHIP_SUSPENDED';
  }

  await AuditLog.create({
    society: societyId,
    actor: adminUserId,
    action,
    entityType: 'Membership',
    entityId: membership._id,
    metadata: {
      previousRole,
      newRole: membership.role,
      previousRoles,
      newRoles: membership.roles,
      previousStatus,
      newStatus: membership.status,
      ...(shopIds !== undefined ? { shopIds } : {}),
    },
  });

  const dto = toMembershipDTO(membership);
  if (populatedShops) {
    dto.shops = populatedShops.map(toShopDTO);
  }
  return dto;
};

module.exports = {
  listUserSocieties,
  listSocietyMembers,
  updateSocietyMember,
};
