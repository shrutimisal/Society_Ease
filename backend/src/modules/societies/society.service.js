const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const { signInvitationToken } = require('../../utils/jwt');
const User = require('../users/user.model');
const Society = require('./society.model');
const Flat = require('../flats/flat.model');
const Membership = require('../memberships/membership.model');
const ResidentProfile = require('../residentProfiles/residentProfile.model');
const AuditLog = require('../audit/auditLog.model');
const { toSocietyDTO, toFlatDTO, toMembershipDTO } = require('./society.dto');

const listUserSocieties = async (userId) => {
  const memberships = await Membership.find({ user: userId })
    .populate('society')
    .populate('flat');
  const resolvedMemberships = await Promise.all(
    memberships.map(async (membership) => {
      let society = membership.society;
      if (society && society.isActive === undefined) {
        society = await Society.findById(society._id || society);
      }
      if (!society || !society.isActive) return null;

      return {
        society: toSocietyDTO(society),
        membership: {
          id: String(membership._id),
          role: membership.role,
          roles: toMembershipDTO(membership).roles,
          status: membership.status,
          flatId: membership.flat
            ? String(membership.flat._id || membership.flat)
            : null,
          flat:
            membership.flat &&
            typeof membership.flat === 'object' &&
            membership.flat.flatNumber
              ? toFlatDTO(membership.flat)
              : null,
          activatedAt: membership.activatedAt || null,
        },
      };
    })
  );
  return resolvedMemberships.filter(Boolean);
};

const inviteMember = async ({
  societyId,
  adminUserId,
  email,
  role,
  flatId,
}) => {
  if (flatId) {
    const flat = await Flat.findOne({ _id: flatId, society: societyId });
    if (!flat) {
      throw new AppError('Flat not found in this society', 404);
    }
    const residentProfile = await ResidentProfile.findOne({
      society: societyId,
      flat: flatId,
    }).select('_id');
    if (residentProfile) {
      throw new AppError(
        'Use the designated resident account invitation workflow for this flat',
        409
      );
    }
  }

  const targetUser = await User.findOne({ email });

  if (targetUser) {
    const existingMembership = await Membership.findOne({
      user: targetUser._id,
      society: societyId,
    });
    if (existingMembership) {
      throw new AppError(
        'User already has a membership in this society',
        409
      );
    }

    const membership = await Membership.create({
      user: targetUser._id,
      society: societyId,
      flat: flatId,
      role,
      status: 'invited',
      invitedBy: adminUserId,
    });

    await AuditLog.create({
      society: societyId,
      actor: adminUserId,
      action: 'MEMBERSHIP_INVITED',
      entityType: 'Membership',
      entityId: membership._id,
      metadata: {
        role,
        flatId,
        invitationMode: 'existing_user',
      },
    });

    return {
      invitationType: 'membership_created',
      membership: toMembershipDTO(membership),
    };
  }

  const { token, expiresIn } = signInvitationToken({
    email,
    societyId,
    role,
    flatId,
    invitedBy: adminUserId,
  });

  await AuditLog.create({
    society: societyId,
    actor: adminUserId,
    action: 'MEMBERSHIP_INVITED',
    entityType: 'Society',
    entityId: societyId,
    metadata: {
      invitedEmail: email,
      role,
      flatId,
      invitationMode: 'registration_required',
    },
  });

  return {
    invitationType: 'registration_required',
    invitationToken: token,
    expiresIn,
    email,
    societyId,
    role,
    flatId,
  };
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

  const previousRole = membership.role;
  const previousRoles = Array.isArray(membership.roles)
    ? [...membership.roles]
    : [membership.role];
  const previousStatus = membership.status;

  if (role !== undefined) {
    membership.role = role;
    membership.roles = [role];
  } else if (roles !== undefined) {
    membership.roles = roles;
    if (!roles.includes(membership.role)) {
      membership.role =
        roles.find((assignedRole) =>
          ['treasurer', 'secretary', 'admin'].includes(assignedRole)
        ) || roles[0];
    }
  }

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
    },
  });

  return toMembershipDTO(membership);
};

module.exports = {
  listUserSocieties,
  inviteMember,
  listSocietyMembers,
  updateSocietyMember,
};
