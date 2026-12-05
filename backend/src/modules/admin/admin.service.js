const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const Society = require('../societies/society.model');
const Flat = require('../flats/flat.model');
const User = require('../users/user.model');
const AuditLog = require('../audit/auditLog.model');
const Membership = require('../memberships/membership.model');
const ResidentProfile = require('../residentProfiles/residentProfile.model');
const Invitation = require('../invitations/invitation.model');
const {
  parseCsv,
  normalizeImportRows,
  getCommitteeAssignmentWarnings,
} = require('./csvImport');
const {
  getMembershipRoles,
  normalizeMembershipRoles,
} = require('../memberships/membership.roles');
const {
  buildUsernameBase,
  normalizeUsername,
} = require('../residentProfiles/residentProfile.utils');
const {
  generateInvitationCode,
  hashInvitationCode,
} = require('../invitations/invitation.utils');

const withTransaction = async (operation) => {
  const session = await mongoose.startSession();
  try {
    let result;
    await session.withTransaction(async () => {
      result = await operation(session);
    });
    return result;
  } finally {
    await session.endSession();
  }
};

const findSociety = async (societyId) => {
  const society = await Society.findById(societyId);
  if (!society || !society.isActive) {
    throw new AppError('Society not found or inactive', 404);
  }
  return society;
};

const getExistingCommitteeRoles = async (societyId) => {
  const [profiles, memberships] = await Promise.all([
    ResidentProfile.find({ society: societyId }).select(
      'user assignedMembershipRole'
    ),
    Membership.find({ society: societyId }).select('user role roles'),
  ]);
  const membershipUsers = new Set(
    memberships.map((membership) => String(membership.user))
  );
  const roles = memberships.flatMap((membership) =>
    getMembershipRoles(membership).filter((role) =>
      ['treasurer', 'secretary'].includes(role)
    )
  );
  for (const profile of profiles) {
    if (!profile.user || !membershipUsers.has(String(profile.user))) {
      const role = profile.assignedMembershipRole || 'resident';
      if (['treasurer', 'secretary'].includes(role)) roles.push(role);
    }
  }
  return roles;
};

const createSociety = async ({ actorId, input }) => {
  const duplicate = await Society.findOne({ code: input.code }).select('_id');
  if (duplicate) throw new AppError('Society code is already in use', 409);

  return withTransaction(async (session) => {
    const [society] = await Society.create([input], { session });
    await AuditLog.create(
      [
        {
          society: society._id,
          actor: actorId,
          action: 'SOCIETY_CREATED',
          entityType: 'Society',
          entityId: society._id,
          metadata: { onboarding: 'first_society' },
        },
      ],
      { session }
    );
    return society;
  });
};

const previewFlatsCsv = async ({ societyId, csvText }) => {
  const society = await findSociety(societyId);
  if (!society.code) {
    throw new AppError('Society code must be configured before importing flats', 409);
  }

  let parsedRows;
  try {
    parsedRows = parseCsv(csvText);
  } catch (error) {
    throw new AppError(error.message, 400);
  }

  const { rows, errors } = normalizeImportRows(parsedRows, society.wings || []);
  const existingFlats = await Flat.find({ society: societyId })
    .select('wing flatNumber')
    .lean();
  const existingKeys = new Set(
    existingFlats.map(
      (flat) => `${flat.wing.toUpperCase()}\u0000${flat.flatNumber.toUpperCase()}`
    )
  );
  const validRows = [];
  for (let index = 0; index < rows.length; index += 1) {
    const row = rows[index];
    const key = `${row.wing.toUpperCase()}\u0000${row.flatNumber.toUpperCase()}`;
    if (existingKeys.has(key)) {
      errors.push({
        row: row.rowNumber,
        field: 'flatNumber',
        message: 'A flat with this wing and flat number already exists',
      });
    } else {
      validRows.push(row);
    }
  }

  const existingRoles = await getExistingCommitteeRoles(societyId);
  return {
    valid: errors.length === 0,
    totalRows: parsedRows.length,
    validRows,
    errors,
    warnings: getCommitteeAssignmentWarnings(validRows, existingRoles),
  };
};

const allocateUsernames = async ({ society, rows }) => {
  const usernames = [];
  const selected = new Set();
  for (const row of rows) {
    const base = normalizeUsername(
      buildUsernameBase({
        wing: row.wing,
        flatNumber: row.flatNumber,
        societyCode: society.code,
      })
    );
    if (!base) throw new AppError('Could not generate an assigned username', 400);
    let username = base;
    let suffix = 2;
    while (
      selected.has(username) ||
      (await ResidentProfile.exists({ username })) ||
      (await User.exists({ username }))
    ) {
      username = `${base}-${suffix++}`;
    }
    selected.add(username);
    usernames.push(username);
  }
  return usernames;
};

const importFlatsCsv = async ({
  societyId,
  actorId,
  csvText,
  confirmCommitteeRoleWarnings = false,
}) => {
  const preview = await previewFlatsCsv({ societyId, csvText });
  if (!preview.valid) return { ...preview, imported: false };
  if (preview.warnings.length && !confirmCommitteeRoleWarnings) {
    return {
      ...preview,
      imported: false,
      requiresRoleWarningConfirmation: true,
    };
  }
  const society = await findSociety(societyId);
  const usernames = await allocateUsernames({
    society,
    rows: preview.validRows,
  });

  try {
    const imported = await withTransaction(async (session) => {
      const flatDocuments = preview.validRows.map((row) => ({
        society: society._id,
        wing: row.wing,
        flatNumber: row.flatNumber,
        areaSqFt: row.areaSqFt,
        flatType: row.flatType,
        parkingNumber: row.parkingNumber,
        parkingDetails: row.parkingDetails,
      }));
      const flats = await Flat.insertMany(flatDocuments, { session });
      const profileDocuments = flats.map((flat, index) => {
        const row = preview.validRows[index];
        return {
          society: society._id,
          flat: flat._id,
          username: usernames[index],
          assignedMembershipRole: row.assignedMembershipRole,
          residentName: row.residentName,
          ownerName: row.ownerName,
          contactEmail: row.contactEmail,
          contactPhone: row.contactPhone,
        };
      });
      const profiles = await ResidentProfile.insertMany(profileDocuments, {
        session,
      });
      await AuditLog.insertMany(
        profiles.map((profile) => ({
          society: society._id,
          actor: actorId,
          action: 'RESIDENT_PROFILE_CREATED',
          entityType: 'ResidentProfile',
          entityId: profile._id,
          metadata: {
            flatId: String(profile.flat),
            assignedMembershipRole: profile.assignedMembershipRole,
            roles: getMembershipRoles({
              role: profile.assignedMembershipRole,
              roles: [profile.assignedMembershipRole],
            }),
          },
        })),
        { session }
      );
      return profiles.map((profile, index) =>
        toResidentProfileDTO(profile, flats[index])
      );
    });
    return {
      valid: true,
      totalRows: preview.totalRows,
      imported: true,
      warnings: preview.warnings,
      profiles: imported,
    };
  } catch (error) {
    if (error && error.code === 11000) {
      throw new AppError(
        'The import conflicts with an existing flat or resident username',
        409
      );
    }
    throw error;
  }
};

const toResidentProfileDTO = (profile, flat = profile.flat) => ({
  id: String(profile._id),
  societyId: String(profile.society),
  flatId: String(flat?._id || profile.flat),
  username: profile.username,
  assignedMembershipRole: profile.assignedMembershipRole || 'resident',
  residentName: profile.residentName,
  ownerName: profile.ownerName || null,
  contactEmail: profile.contactEmail || null,
  contactPhone: profile.contactPhone || null,
  status: profile.status,
  activatedAt: profile.activatedAt || null,
  flat: flat && typeof flat === 'object' && typeof flat.wing === 'string'
    ? {
        wing: flat.wing,
        flatNumber: flat.flatNumber,
        areaSqFt: flat.areaSqFt ?? null,
        flatType: flat.flatType ?? null,
        parkingNumber: flat.parkingNumber ?? null,
        parkingDetails: flat.parkingDetails ?? null,
      }
    : null,
});

const listResidentAccounts = async ({ societyId }) => {
  await findSociety(societyId);
  const profiles = await ResidentProfile.find({ society: societyId })
    .populate('flat')
    .sort({ username: 1 });
  const invitations = await Invitation.find({
    profile: { $in: profiles.map((profile) => profile._id) },
  });
  const memberships = await Membership.find({
    society: societyId,
    user: { $in: profiles.map((profile) => profile.user).filter(Boolean) },
  }).select('user status role roles');
  const invitationsByProfile = new Map(
    invitations.map((invitation) => [String(invitation.profile), invitation])
  );
  const membershipByUser = new Map(
    memberships.map((membership) => [String(membership.user), membership])
  );

  return profiles.map((profile) => {
    const invitation = invitationsByProfile.get(String(profile._id));
    const membership = profile.user
      ? membershipByUser.get(String(profile.user))
      : null;
    let invitationStatus = 'not_issued';
    if (invitation?.consumedAt) invitationStatus = 'consumed';
    else if (invitation?.revokedAt) invitationStatus = 'revoked';
    else if (invitation && invitation.expiresAt <= new Date()) {
      invitationStatus = 'expired';
    } else if (invitation) invitationStatus = 'active';
    return {
      ...toResidentProfileDTO(profile),
      membershipStatus: membership?.status || null,
      roles: membership
        ? getMembershipRoles(membership)
        : normalizeMembershipRoles(
            profile.assignedMembershipRole || 'resident',
            [profile.assignedMembershipRole || 'resident']
          ),
      invitation: invitation
        ? {
            status: invitationStatus,
            expiresAt: invitation.expiresAt,
            issuedAt: invitation.updatedAt || invitation.createdAt,
          }
        : { status: invitationStatus, expiresAt: null, issuedAt: null },
    };
  });
};

const getInvitationExpiry = () => {
  const configured = process.env.RESIDENT_INVITE_TTL_DAYS;
  const days = configured === undefined ? 14 : Number(configured);
  if (!Number.isInteger(days) || days < 1 || days > 30) {
    throw new AppError('RESIDENT_INVITE_TTL_DAYS must be between 1 and 30', 500);
  }
  return new Date(Date.now() + days * 24 * 60 * 60 * 1000);
};

const issueResidentInvitation = async ({
  societyId,
  profileId,
  actorId,
}) => {
  return withTransaction(async (session) => {
    const profile = await ResidentProfile.findOne({
      _id: profileId,
      society: societyId,
    }).session(session);
    if (!profile) throw new AppError('Resident profile not found', 404);
    if (profile.status !== 'eligible' || profile.user) {
      throw new AppError('Only an unclaimed resident account can receive an invitation', 409);
    }

    let invitation = await Invitation.findOne({ profile: profile._id }).session(
      session
    );
    if (invitation?.consumedAt) {
      throw new AppError('An activated resident account cannot be re-invited', 409);
    }
    const code = generateInvitationCode();
    const expiresAt = getInvitationExpiry();
    const codeHash = hashInvitationCode(code);
    if (invitation) {
      invitation.codeHash = codeHash;
      invitation.expiresAt = expiresAt;
      invitation.revokedAt = null;
      invitation.consumedAt = null;
      invitation.issuedBy = actorId;
      await invitation.save({ session });
    } else {
      [invitation] = await Invitation.create(
        [
          {
            profile: profile._id,
            society: profile.society,
            flat: profile.flat,
            codeHash,
            expiresAt,
            issuedBy: actorId,
          },
        ],
        { session }
      );
    }
    await AuditLog.create(
      [
        {
          society: societyId,
          actor: actorId,
          action: 'INVITATION_ISSUED',
          entityType: 'Invitation',
          entityId: invitation._id,
          metadata: { profileId: String(profile._id), expiresAt },
        },
      ],
      { session }
    );
    return {
      username: profile.username,
      code,
      expiresAt,
      profileId: String(profile._id),
      flatId: String(profile.flat),
    };
  });
};

const revokeResidentInvitation = async ({
  societyId,
  profileId,
  actorId,
}) =>
  withTransaction(async (session) => {
    const profile = await ResidentProfile.findOne({
      _id: profileId,
      society: societyId,
    }).session(session);
    if (!profile) throw new AppError('Resident profile not found', 404);
    const invitation = await Invitation.findOne({
      profile: profile._id,
    }).session(session);
    if (!invitation || invitation.revokedAt || invitation.consumedAt) {
      throw new AppError('No revocable invitation exists for this resident', 409);
    }
    invitation.revokedAt = new Date();
    await invitation.save({ session });
    await AuditLog.create(
      [
        {
          society: societyId,
          actor: actorId,
          action: 'INVITATION_REVOKED',
          entityType: 'Invitation',
          entityId: invitation._id,
          metadata: { profileId: String(profile._id) },
        },
      ],
      { session }
    );
    return { profileId: String(profile._id), revokedAt: invitation.revokedAt };
  });

const correctResidentUsername = async ({
  societyId,
  profileId,
  actorId,
  username,
}) =>
  withTransaction(async (session) => {
    const profile = await ResidentProfile.findOne({
      _id: profileId,
      society: societyId,
    }).session(session);
    if (!profile) throw new AppError('Resident profile not found', 404);
    const duplicateProfile = await ResidentProfile.findOne({
      username,
      _id: { $ne: profile._id },
    }).session(session);
    const duplicateUser = await User.findOne({
      username,
      ...(profile.user ? { _id: { $ne: profile.user } } : {}),
    }).session(session);
    if (duplicateProfile || duplicateUser) {
      throw new AppError('Username is already assigned to another account', 409);
    }
    const previousUsername = profile.username;
    profile.username = username;
    await profile.save({ session });
    if (profile.user) {
      const user = await User.findById(profile.user).session(session);
      if (!user) throw new AppError('Linked user account was not found', 409);
      user.username = username;
      await user.save({ session });
    }
    await AuditLog.create(
      [
        {
          society: societyId,
          actor: actorId,
          action: 'RESIDENT_USERNAME_CHANGED',
          entityType: 'ResidentProfile',
          entityId: profile._id,
          metadata: { previousUsername, newUsername: username },
        },
      ],
      { session }
    );
    return { profileId: String(profile._id), username };
  });

module.exports = {
  createSociety,
  previewFlatsCsv,
  importFlatsCsv,
  listResidentAccounts,
  issueResidentInvitation,
  revokeResidentInvitation,
  correctResidentUsername,
  toResidentProfileDTO,
};
