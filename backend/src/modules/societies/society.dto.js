const { toIdString, toUserDTO } = require('../auth/auth.dto');
const {
  getMembershipRoles,
  getDashboardPermissions,
} = require('../memberships/membership.roles');

const toSocietyDTO = (society) => {
  if (!society) return null;
  return {
    id: toIdString(society._id || society.id),
    name: society.name,
    code: society.code || null,
    registrationNumber: society.registrationNumber || null,
    address: society.address,
    city: society.city,
    state: society.state,
    pincode: society.pincode,
    totalWings: society.totalWings ?? 0,
    totalFlats: society.totalFlats ?? 0,
    totalShops: society.totalShops ?? 0,
    wings: Array.isArray(society.wings) ? society.wings : [],
    isActive: Boolean(society.isActive),
  };
};

const toFlatDTO = (flat) => {
  if (!flat) return null;
  return {
    id: toIdString(flat._id || flat.id),
    wing: flat.wing,
    flatNumber: flat.flatNumber,
    floor: flat.floor ?? null,
    areaSqFt: flat.areaSqFt ?? null,
    flatType: flat.flatType ?? null,
    parkingNumber: flat.parkingNumber ?? null,
    parkingDetails: flat.parkingDetails ?? null,
  };
};

const toShopDTO = (shop) => {
  if (!shop) return null;
  return {
    id: toIdString(shop._id || shop.id),
    societyId: toIdString(shop.society),
    shopNumber: shop.shopNumber,
    shopName: shop.shopName ?? null,
    isActive: shop.isActive !== false,
  };
};

const toMembershipDTO = (membership) => {
  if (!membership) return null;
  const roles = getMembershipRoles(membership);
  const rawShops = Array.isArray(membership.shops) ? membership.shops : [];
  const shopIds = rawShops.map((shop) => toIdString(shop)).filter(Boolean);
  const populatedShops = rawShops
    .filter((shop) => shop && typeof shop === 'object' && shop.shopNumber)
    .map(toShopDTO);

  const dto = {
    id: toIdString(membership._id || membership.id),
    userId: toIdString(membership.user),
    societyId: toIdString(membership.society),
    flatId: toIdString(membership.flat),
    shopIds,
    role: membership.role,
    roles,
    dashboardPermissions: getDashboardPermissions(roles),
    status: membership.status,
    approvedBy: toIdString(membership.approvedBy),
    activatedAt: membership.activatedAt || null,
    createdAt: membership.createdAt || null,
  };

  if (
    membership.user &&
    typeof membership.user === 'object' &&
    membership.user.email
  ) {
    dto.user = toUserDTO(membership.user);
  }

  if (
    membership.society &&
    typeof membership.society === 'object' &&
    membership.society.name
  ) {
    dto.society = toSocietyDTO(membership.society);
  }

  if (
    membership.flat &&
    typeof membership.flat === 'object' &&
    membership.flat.flatNumber
  ) {
    dto.flat = toFlatDTO(membership.flat);
  }

  if (populatedShops.length > 0) {
    dto.shops = populatedShops;
  }

  return dto;
};

module.exports = {
  toSocietyDTO,
  toFlatDTO,
  toShopDTO,
  toMembershipDTO,
};
