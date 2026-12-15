const VALID_ROLES = Object.freeze([
  'resident',
  'shop_owner',
  'treasurer',
  'secretary',
  'admin',
]);
const SELF_ASSIGNABLE_ROLES = Object.freeze(['resident']);
const PRIVILEGED_ROLES = Object.freeze(['treasurer', 'secretary', 'admin']);

const normalizeMembershipRoles = (primaryRole, assignedRoles = []) => {
  const roles = new Set(Array.isArray(assignedRoles) ? assignedRoles : []);
  if (VALID_ROLES.includes(primaryRole)) {
    roles.add(primaryRole);
  } else if (roles.size === 0) {
    roles.add(primaryRole);
  }
  if (
    (roles.has('treasurer') || roles.has('secretary')) &&
    !roles.has('shop_owner')
  ) {
    roles.add('resident');
  }
  if ([...roles].some((role) => !VALID_ROLES.includes(role))) {
    return [...roles];
  }
  return VALID_ROLES.filter((role) => roles.has(role));
};

const getMembershipRoles = (membership) => {
  const assignedRoles = Array.isArray(membership?.roles)
    ? membership.roles
    : [];
  return normalizeMembershipRoles(membership?.role, assignedRoles);
};

const getPrimaryMembershipRole = (roles, fallback = 'resident') =>
  roles.includes(fallback)
    ? fallback
    : roles.find((role) => ['treasurer', 'secretary', 'admin'].includes(role)) ||
      roles[0] ||
      'resident';

const isDashboardCapableRole = (role) =>
  ['resident', 'shop_owner', 'treasurer', 'secretary'].includes(role);

const getDashboardPermissions = (roles) =>
  roles.filter((role) => {
    if (role === 'shop_owner') {
      return !roles.includes('resident');
    }
    return ['resident', 'treasurer', 'secretary'].includes(role);
  });

module.exports = {
  VALID_ROLES,
  SELF_ASSIGNABLE_ROLES,
  PRIVILEGED_ROLES,
  normalizeMembershipRoles,
  getMembershipRoles,
  getPrimaryMembershipRole,
  isDashboardCapableRole,
  getDashboardPermissions,
};
