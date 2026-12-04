const { toIdString, toUserDTO } = require('../auth/auth.dto');

const toSocietyDTO = (society) => {
  if (!society) return null;
  return {
    id: toIdString(society._id || society.id),
    name: society.name,
    registrationNumber: society.registrationNumber || null,
    address: society.address,
    city: society.city,
    state: society.state,
    pincode: society.pincode,
    totalWings: society.totalWings ?? 0,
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
    flatType: flat.flatType ?? null,
  };
};

const toMembershipDTO = (membership) => {
  if (!membership) return null;

  const dto = {
    id: toIdString(membership._id || membership.id),
    userId: toIdString(membership.user),
    societyId: toIdString(membership.society),
    flatId: toIdString(membership.flat),
    role: membership.role,
    status: membership.status,
    invitedBy: toIdString(membership.invitedBy),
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

  return dto;
};

module.exports = {
  toSocietyDTO,
  toFlatDTO,
  toMembershipDTO,
};
