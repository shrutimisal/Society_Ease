const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const Society = require('../societies/society.model');
const Flat = require('../flats/flat.model');
const Shop = require('../shops/shop.model');
const ShopProfile = require('../shops/shopProfile.model');
const User = require('../users/user.model');
const AuditLog = require('../audit/auditLog.model');
const Membership = require('../memberships/membership.model');
const ResidentProfile = require('../residentProfiles/residentProfile.model');
const {
  parseCsv,
  normalizeImportRows,
  getCommitteeAssignmentWarnings,
} = require('./csvImport');
const {
  parseShopCsv,
  normalizeShopImportRows,
} = require('./shopImport');
const { toShopDTO } = require('../societies/society.dto');
const {
  getMembershipRoles,
  normalizeMembershipRoles,
} = require('../memberships/membership.roles');
const {
  buildUsernameBase,
  normalizeUsername,
} = require('../residentProfiles/residentProfile.utils');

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

const updateSocietyActivationCode = async ({ societyId, actorId, input }) =>
  withTransaction(async (session) => {
    const society = await Society.findOne({ _id: societyId, isActive: true })
      .select('+activationCodeHash')
      .session(session);
    if (!society) {
      throw new AppError('Society not found or inactive', 404);
    }

    const hadConfiguredCode = Boolean(society.activationCodeHash);
    const previousEnabled = Boolean(society.activationCodeEnabled);
    const nextHash = input.activationCodeHash || society.activationCodeHash || null;
    const nextEnabled =
      input.activationCodeEnabled !== undefined
        ? input.activationCodeEnabled
        : previousEnabled;

    if (nextEnabled && !nextHash) {
      throw new AppError(
        'activationCode must be provided before enabling society activation',
        400
      );
    }

    if (input.activationCodeHash) {
      society.activationCodeHash = input.activationCodeHash;
    }
    if (input.activationCodeEnabled !== undefined) {
      society.activationCodeEnabled = input.activationCodeEnabled;
    }

    await society.save({ session });

    await AuditLog.create(
      [
        {
          society: society._id,
          actor: actorId,
          action: 'SOCIETY_UPDATED',
          entityType: 'Society',
          entityId: society._id,
          metadata: {
            activationCodeConfigured: Boolean(nextHash),
            activationCodeUpdated: Boolean(input.activationCodeHash),
            activationCodeRotated: Boolean(input.activationCodeHash && hadConfiguredCode),
            previousEnabled,
            activationCodeEnabled: Boolean(society.activationCodeEnabled),
          },
        },
      ],
      { session }
    );

    return {
      societyId: String(society._id),
      code: society.code || null,
      activationCodeConfigured: Boolean(society.activationCodeHash),
      activationCodeEnabled: Boolean(society.activationCodeEnabled),
    };
  });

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

const allocateUniqueUsername = async ({ base, selected }) => {
  if (!base) throw new AppError('Could not generate an assigned username', 400);
  let username = base;
  let suffix = 2;
  while (
    selected.has(username) ||
    (await ResidentProfile.exists({ username })) ||
    (await ShopProfile.exists({ username })) ||
    (await User.exists({ username }))
  ) {
    username = `${base}-${suffix++}`;
  }
  selected.add(username);
  return username;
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
    usernames.push(await allocateUniqueUsername({ base, selected }));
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
  const memberships = await Membership.find({
    society: societyId,
    user: { $in: profiles.map((profile) => profile.user).filter(Boolean) },
  }).select('user status role roles');
  const membershipByUser = new Map(
    memberships.map((membership) => [String(membership.user), membership])
  );

  return profiles.map((profile) => {
    const membership = profile.user
      ? membershipByUser.get(String(profile.user))
      : null;
    return {
      ...toResidentProfileDTO(profile),
      membershipStatus: membership?.status || null,
      roles: membership
        ? getMembershipRoles(membership)
        : normalizeMembershipRoles(
            profile.assignedMembershipRole || 'resident',
            [profile.assignedMembershipRole || 'resident']
          ),
    };
  });
};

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
    const duplicateShopProfile = await ShopProfile.findOne({
      username,
    }).session(session);
    const duplicateUser = await User.findOne({
      username,
      ...(profile.user ? { _id: { $ne: profile.user } } : {}),
    }).session(session);
    if (duplicateProfile || duplicateShopProfile || duplicateUser) {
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

const toShopProfileDTO = (profile, shops = profile.shops) => ({
  id: String(profile._id),
  societyId: String(profile.society),
  shopIds: Array.isArray(profile.shops)
    ? profile.shops.map((shop) => String(shop._id || shop))
    : [],
  username: profile.username,
  assignedMembershipRole: profile.assignedMembershipRole || 'shop_owner',
  ownerName: profile.ownerName,
  contactEmail: profile.contactEmail || null,
  contactPhone: profile.contactPhone || null,
  status: profile.status,
  activatedAt: profile.activatedAt || null,
  shops: Array.isArray(shops)
    ? shops
        .filter((shop) => shop && typeof shop === 'object' && shop.shopNumber)
        .map(toShopDTO)
    : [],
});

const resolveExistingUsernameLink = async ({
  societyId,
  username,
  session = null,
}) => {
  const withOptSession = (query) =>
    session && typeof query?.session === 'function' ? query.session(session) : query;

  const user = await withOptSession(
    User.findOne({ username }).select('_id username fullName isActive')
  );
  if (user) {
    const membership = await withOptSession(
      Membership.findOne({
        user: user._id,
        society: societyId,
      })
    );
    if (membership) {
      if (membership.status === 'suspended') {
        return { type: 'suspended_membership', user, membership };
      }
      return { type: 'membership', user, membership };
    }
  }
  const shopProfile = await withOptSession(
    ShopProfile.findOne({
      society: societyId,
      username,
    })
  );
  if (shopProfile) {
    if (shopProfile.status === 'suspended') {
      return { type: 'suspended_profile', profile: shopProfile };
    }
    return { type: 'shop_profile', profile: shopProfile };
  }
  return null;
};

const attachShopsToExistingMembership = async ({
  society,
  membershipId,
  shops,
  session,
}) => {
  const shopIds = shops.map((shop) => shop._id);
  const validSocietyShops = await Shop.find({
    _id: { $in: shopIds },
    society: society._id,
  }).session(session);
  if (validSocietyShops.length !== shopIds.length) {
    throw new AppError('One or more shops do not belong to this society', 404);
  }

  const membership = await Membership.findOne({
    _id: membershipId,
    society: society._id,
  }).session(session);
  if (!membership || membership.status === 'suspended') {
    throw new AppError(
      'Active or invited member in this society was not found',
      409
    );
  }
  const currentRoles = getMembershipRoles(membership);
  if (currentRoles.includes('resident') && !membership.flat) {
    throw new AppError(
      'Cannot assign shops to a resident membership without an assigned flat',
      409
    );
  }

  const conflictingMembership = await Membership.findOne({
    society: society._id,
    shops: { $in: shopIds },
    _id: { $ne: membership._id },
  }).session(session);
  if (conflictingMembership) {
    throw new AppError(
      'One or more shops are already assigned to another member in this society',
      409
    );
  }

  const reservedProfile = await ShopProfile.findOne({
    society: society._id,
    shops: { $in: shopIds },
    user: { $ne: membership.user },
  }).session(session);
  if (reservedProfile) {
    throw new AppError(
      'One or more shops are reserved for a designated shop owner profile',
      409
    );
  }

  const seen = new Set((membership.shops || []).map((id) => String(id._id || id)));
  const mergedShopIds = [...(membership.shops || [])];
  for (const shopId of shopIds) {
    if (!seen.has(String(shopId))) {
      seen.add(String(shopId));
      mergedShopIds.push(shopId);
    }
  }
  membership.shops = mergedShopIds;

  const currentMemberRoles = getMembershipRoles(membership);
  membership.roles =
    !membership.flat &&
    !currentMemberRoles.includes('resident') &&
    !currentMemberRoles.includes('admin') &&
    !currentMemberRoles.includes('shop_owner')
      ? [...currentMemberRoles, 'shop_owner']
      : currentMemberRoles;

  membership.$locals.authorizedOperation = true;
  await membership.save({ session });
  return membership;
};

const previewShopsCsv = async ({ societyId, csvText }) => {
  const society = await findSociety(societyId);
  if (!society.code) {
    throw new AppError('Society code must be configured before importing shops', 409);
  }

  let parsedRows;
  try {
    parsedRows = parseShopCsv(csvText);
  } catch (error) {
    throw new AppError(error.message, 400);
  }

  const { rows, errors } = normalizeShopImportRows(parsedRows);
  const existingShops = await Shop.find({ society: societyId })
    .select('shopNumber')
    .lean();
  const existingKeys = new Set(
    existingShops.map((shop) => shop.shopNumber.trim().toUpperCase())
  );

  const validRows = [];
  for (const row of rows) {
    if (existingKeys.has(row.shopNumber.toUpperCase())) {
      errors.push({
        row: row.rowNumber,
        field: 'shopNumber',
        message: 'A shop with this shop number already exists',
      });
      continue;
    }
    if (row.existingUsername) {
      const target = await resolveExistingUsernameLink({
        societyId,
        username: row.existingUsername,
      });
      if (!target) {
        errors.push({
          row: row.rowNumber,
          field: 'existingUsername',
          message: 'existingUsername does not match an active member or shop profile in this society',
        });
        continue;
      }
      if (
        target.type === 'suspended_membership' ||
        target.type === 'suspended_profile'
      ) {
        errors.push({
          row: row.rowNumber,
          field: 'existingUsername',
          message: 'existingUsername belongs to a suspended account in this society',
        });
        continue;
      }
      if (
        target.type === 'membership' &&
        getMembershipRoles(target.membership).includes('resident') &&
        !target.membership.flat
      ) {
        errors.push({
          row: row.rowNumber,
          field: 'existingUsername',
          message: 'Cannot assign shops to a resident membership without an assigned flat',
        });
        continue;
      }
    }
    validRows.push(row);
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

const importShopsCsv = async ({
  societyId,
  actorId,
  csvText,
  confirmCommitteeRoleWarnings = false,
}) => {
  const preview = await previewShopsCsv({ societyId, csvText });
  if (!preview.valid) return { ...preview, imported: false };
  if (preview.warnings.length && !confirmCommitteeRoleWarnings) {
    return {
      ...preview,
      imported: false,
      requiresRoleWarningConfirmation: true,
    };
  }

  const society = await findSociety(societyId);
  const selectedUsernames = new Set();

  // Group rows only by explicit existingUsername or explicit ownerGroup (never by shared contactEmail)
  const ownerGroups = [];
  const groupByKey = new Map();
  for (const row of preview.validRows) {
    const groupKey = row.existingUsername
      ? `user:${row.existingUsername}`
      : row.ownerGroup
      ? `ownerGroup:${row.ownerGroup}`
      : `row:${row.rowNumber}`;
    let group = groupByKey.get(groupKey);
    if (!group) {
      group = {
        key: groupKey,
        existingUsername: row.existingUsername,
        primaryRow: row,
        rows: [],
      };
      groupByKey.set(groupKey, group);
      ownerGroups.push(group);
    }
    group.rows.push(row);
  }

  for (const group of ownerGroups) {
    if (!group.existingUsername) {
      const base = normalizeUsername(
        `SHOP-${group.primaryRow.shopNumber}-${society.code}`
      );
      group.allocatedUsername = await allocateUniqueUsername({
        base,
        selected: selectedUsernames,
      });
    }
  }

  try {
    const imported = await withTransaction(async (session) => {
      const createdShops = await Shop.insertMany(
        preview.validRows.map((row) => ({
          society: society._id,
          shopNumber: row.shopNumber,
          shopName: row.shopName,
          isActive: row.isActive,
        })),
        { session }
      );

      const shopByRowNumber = new Map(
        preview.validRows.map((row, idx) => [row.rowNumber, createdShops[idx]])
      );

      const profiles = [];
      const linkedMemberships = [];

      for (const group of ownerGroups) {
        const groupShops = group.rows.map((r) => shopByRowNumber.get(r.rowNumber));
        const groupShopIds = groupShops.map((s) => s._id);

        if (group.existingUsername) {
          const target = await resolveExistingUsernameLink({
            societyId: society._id,
            username: group.existingUsername,
            session,
          });
          if (target?.type === 'membership') {
            const membership = await attachShopsToExistingMembership({
              society,
              membershipId: target.membership._id,
              shops: groupShops,
              session,
            });
            linkedMemberships.push({
              membershipId: String(membership._id),
              username: group.existingUsername,
              shopIds: groupShopIds.map(String),
            });
            continue;
          }
          if (target?.type === 'shop_profile') {
            const shopProfile = await ShopProfile.findOne({
              _id: target.profile._id,
              society: society._id,
            }).session(session);
            if (!shopProfile || shopProfile.status === 'suspended') {
              throw new AppError(
                `Could not link shops to suspended or missing profile "${group.existingUsername}"`,
                409
              );
            }
            const seenProfileShops = new Set(
              (shopProfile.shops || []).map((id) => String(id._id || id))
            );
            const mergedProfileShops = [...(shopProfile.shops || [])];
            for (const shopId of groupShopIds) {
              if (!seenProfileShops.has(String(shopId))) {
                seenProfileShops.add(String(shopId));
                mergedProfileShops.push(shopId);
              }
            }
            shopProfile.shops = mergedProfileShops;
            await shopProfile.save({ session });
            profiles.push(toShopProfileDTO(shopProfile, groupShops));
            continue;
          }
          throw new AppError(
            `Could not resolve existingUsername "${group.existingUsername}"`,
            409
          );
        }

        const primary = group.primaryRow;
        const [profile] = await ShopProfile.create(
          [
            {
              society: society._id,
              shops: groupShopIds,
              username: group.allocatedUsername,
              assignedMembershipRole: primary.assignedMembershipRole,
              ownerName: primary.ownerName,
              contactEmail: primary.contactEmail || undefined,
              contactPhone: primary.contactPhone || undefined,
            },
          ],
          { session }
        );
        profiles.push(toShopProfileDTO(profile, groupShops));
      }

      await AuditLog.insertMany(
        createdShops.map((shop) => ({
          society: society._id,
          actor: actorId,
          action: 'SHOP_CREATED',
          entityType: 'Shop',
          entityId: shop._id,
          metadata: { shopNumber: shop.shopNumber, importBatch: true },
        })),
        { session }
      );

      return {
        shops: createdShops.map(toShopDTO),
        profiles,
        linkedMemberships,
      };
    });

    return {
      valid: true,
      totalRows: preview.totalRows,
      imported: true,
      warnings: preview.warnings,
      ...imported,
    };
  } catch (error) {
    if (error && error.code === 11000) {
      throw new AppError(
        'The import conflicts with an existing shop or shop owner username',
        409
      );
    }
    throw error;
  }
};

const createAdminShop = async ({ societyId, actorId, input }) => {
  const society = await findSociety(societyId);
  const existing = await Shop.findOne({
    society: society._id,
    shopNumber: input.shopNumber,
  }).select('_id');
  if (existing) {
    throw new AppError('A shop with this shop number already exists', 409);
  }

  let existingTarget = null;
  if (input.existingUsername) {
    existingTarget = await resolveExistingUsernameLink({
      societyId: society._id,
      username: input.existingUsername,
    });
    if (!existingTarget) {
      throw new AppError(
        'existingUsername does not match an active member or shop profile in this society',
        404
      );
    }
    if (
      existingTarget.type === 'suspended_membership' ||
      existingTarget.type === 'suspended_profile'
    ) {
      throw new AppError(
        'existingUsername belongs to a suspended account in this society',
        409
      );
    }
    if (
      existingTarget.type === 'membership' &&
      getMembershipRoles(existingTarget.membership).includes('resident') &&
      !existingTarget.membership.flat
    ) {
      throw new AppError(
        'Cannot assign shops to a resident membership without an assigned flat',
        409
      );
    }
  } else if (!input.ownerName) {
    throw new AppError(
      'Provide either existingUsername or ownerName for the shop owner',
      400
    );
  }

  const allocatedUsername = existingTarget
    ? null
    : await allocateUniqueUsername({
        base: normalizeUsername(`SHOP-${input.shopNumber}-${society.code}`),
        selected: new Set(),
      });

  return withTransaction(async (session) => {
    const [shop] = await Shop.create(
      [
        {
          society: society._id,
          shopNumber: input.shopNumber,
          shopName: input.shopName,
          isActive: input.isActive,
        },
      ],
      { session }
    );

    let profileDto = null;
    let membershipId = null;
    if (existingTarget?.type === 'membership') {
      const membership = await attachShopsToExistingMembership({
        society,
        membershipId: existingTarget.membership._id,
        shops: [shop],
        session,
      });
      membershipId = String(membership._id);
    } else if (existingTarget?.type === 'shop_profile') {
      const profile = await ShopProfile.findOne({
        _id: existingTarget.profile._id,
        society: society._id,
      }).session(session);
      if (!profile || profile.status === 'suspended') {
        throw new AppError(
          'Shop owner profile is missing or suspended in this society',
          409
        );
      }
      const seenProfileShops = new Set(
        (profile.shops || []).map((id) => String(id._id || id))
      );
      if (!seenProfileShops.has(String(shop._id))) {
        profile.shops = [...(profile.shops || []), shop._id];
      }
      await profile.save({ session });
      profileDto = toShopProfileDTO(profile, [shop]);
    } else {
      const assignedRole = input.assignedMembershipRole || 'shop_owner';
      const [profile] = await ShopProfile.create(
        [
          {
            society: society._id,
            shops: [shop._id],
            username: allocatedUsername,
            assignedMembershipRole: assignedRole,
            ownerName: input.ownerName,
            contactEmail: input.contactEmail,
            contactPhone: input.contactPhone,
          },
        ],
        { session }
      );
      profileDto = toShopProfileDTO(profile, [shop]);
    }

    await AuditLog.create(
      [
        {
          society: society._id,
          actor: actorId,
          action: 'SHOP_CREATED',
          entityType: 'Shop',
          entityId: shop._id,
          metadata: {
            shopNumber: shop.shopNumber,
            membershipId,
            profileId: profileDto?.id || null,
          },
        },
      ],
      { session }
    );

    return {
      shop: toShopDTO(shop),
      profile: profileDto,
      membershipId,
    };
  });
};

const listShopAccounts = async ({ societyId }) => {
  await findSociety(societyId);
  const profiles = await ShopProfile.find({ society: societyId })
    .populate('shops')
    .sort({ username: 1 });
  return profiles.map((profile) => toShopProfileDTO(profile));
};

const correctShopUsername = async ({
  societyId,
  profileId,
  actorId,
  username,
}) =>
  withTransaction(async (session) => {
    const profile = await ShopProfile.findOne({
      _id: profileId,
      society: societyId,
    }).session(session);
    if (!profile) throw new AppError('Shop owner profile not found', 404);
    const duplicateShopProfile = await ShopProfile.findOne({
      username,
      _id: { $ne: profile._id },
    }).session(session);
    const duplicateResidentProfile = await ResidentProfile.findOne({
      username,
    }).session(session);
    const duplicateUser = await User.findOne({
      username,
      ...(profile.user ? { _id: { $ne: profile.user } } : {}),
    }).session(session);
    if (duplicateShopProfile || duplicateResidentProfile || duplicateUser) {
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
          entityType: 'ShopProfile',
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
  updateSocietyActivationCode,
  previewFlatsCsv,
  importFlatsCsv,
  listResidentAccounts,
  correctResidentUsername,
  toResidentProfileDTO,
  previewShopsCsv,
  importShopsCsv,
  createAdminShop,
  listShopAccounts,
  correctShopUsername,
  toShopProfileDTO,
};
