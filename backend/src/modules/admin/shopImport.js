const { parseCsv, getCommitteeAssignmentWarnings } = require('./csvImport');
const { normalizeMembershipRoles } = require('../memberships/membership.roles');

const REQUIRED_SHOP_HEADERS = ['shopNumber', 'shopName', 'ownerName'];
const SHOP_IMPORT_ROLES = Object.freeze([
  'shop_owner',
  'treasurer',
  'secretary',
]);
const ALLOWED_SHOP_HEADERS = new Set([
  ...REQUIRED_SHOP_HEADERS,
  'existingUsername',
  'ownerGroup',
  'role',
  'contactEmail',
  'contactPhone',
  'isActive',
]);

const normalizeShopImportRole = (value) => {
  const normalized = typeof value === 'string'
    ? value.trim().toLowerCase().replace(/\s+/g, '_')
    : '';
  if (!normalized) return 'shop_owner';
  if (normalized === 'shopowner') return 'shop_owner';
  return normalized;
};

const parseShopCsv = (source) =>
  parseCsv(source, {
    requiredHeaders: REQUIRED_SHOP_HEADERS,
    allowedHeaders: ALLOWED_SHOP_HEADERS,
  });

const normalizeShopImportRows = (parsedRows) => {
  const seen = new Set();
  const ownerGroupMeta = new Map();
  const errors = [];
  const rows = [];

  for (const parsed of parsedRows) {
    if (parsed.invalidColumnCount) {
      errors.push({
        row: parsed.rowNumber,
        field: 'row',
        message: 'Column count does not match the CSV header',
      });
      continue;
    }

    const raw = parsed.data;
    const shopNumber = (raw.shopNumber || '').trim();
    const shopName = (raw.shopName || '').trim();
    const ownerName = (raw.ownerName || '').trim();
    const existingUsername = (raw.existingUsername || '').trim().toUpperCase() || null;
    const ownerGroup = (raw.ownerGroup || '').trim().toUpperCase() || null;
    const assignedMembershipRole = normalizeShopImportRole(raw.role);
    const identity = shopNumber.toUpperCase();
    let invalid = false;

    if (!shopNumber || shopNumber.length > 30) {
      errors.push({
        row: parsed.rowNumber,
        field: 'shopNumber',
        message: 'Shop number is required and must be at most 30 characters',
      });
      invalid = true;
    }
    if (!shopName || shopName.length > 100) {
      errors.push({
        row: parsed.rowNumber,
        field: 'shopName',
        message: 'Shop name is required and must be at most 100 characters',
      });
      invalid = true;
    }
    if (!ownerName || ownerName.length > 100) {
      errors.push({
        row: parsed.rowNumber,
        field: 'ownerName',
        message: 'Owner name is required and must be at most 100 characters',
      });
      invalid = true;
    }
    if (!SHOP_IMPORT_ROLES.includes(assignedMembershipRole)) {
      errors.push({
        row: parsed.rowNumber,
        field: 'role',
        message: 'Role must be Shop Owner, Treasurer, or Secretary',
      });
      invalid = true;
    }
    if (seen.has(identity)) {
      errors.push({
        row: parsed.rowNumber,
        field: 'shopNumber',
        message: 'Duplicate shop number in this import',
      });
      invalid = true;
    }
    seen.add(identity);

    let isActive = true;
    if (raw.isActive !== undefined && raw.isActive !== '') {
      const lowered = raw.isActive.trim().toLowerCase();
      if (!['true', 'false', '1', '0', 'yes', 'no'].includes(lowered)) {
        errors.push({
          row: parsed.rowNumber,
          field: 'isActive',
          message: 'isActive must be true or false',
        });
        invalid = true;
      } else {
        isActive = ['true', '1', 'yes'].includes(lowered);
      }
    }

    if (
      existingUsername &&
      !/^[A-Z0-9]+(?:-[A-Z0-9]+)*$/.test(existingUsername)
    ) {
      errors.push({
        row: parsed.rowNumber,
        field: 'existingUsername',
        message: 'existingUsername has an invalid format',
      });
      invalid = true;
    }
    if (
      ownerGroup &&
      (ownerGroup.length > 50 ||
        !/^[A-Z0-9]+(?:[._-][A-Z0-9]+)*$/.test(ownerGroup))
    ) {
      errors.push({
        row: parsed.rowNumber,
        field: 'ownerGroup',
        message: 'ownerGroup has an invalid format',
      });
      invalid = true;
    }
    if (ownerGroup && existingUsername) {
      errors.push({
        row: parsed.rowNumber,
        field: 'ownerGroup',
        message: 'Cannot combine existingUsername and ownerGroup on the same row',
      });
      invalid = true;
    }

    const contactEmail = raw.contactEmail || null;
    if (contactEmail && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(contactEmail)) {
      errors.push({
        row: parsed.rowNumber,
        field: 'contactEmail',
        message: 'Contact email is invalid',
      });
      invalid = true;
    }
    const contactPhone = raw.contactPhone || null;
    if (contactPhone && !/^[+\d\s()-]{7,20}$/.test(contactPhone)) {
      errors.push({
        row: parsed.rowNumber,
        field: 'contactPhone',
        message: 'Contact phone is invalid',
      });
      invalid = true;
    }

    const normalizedEmail = contactEmail ? contactEmail.toLowerCase() : null;
    if (!invalid && ownerGroup) {
      const existingMeta = ownerGroupMeta.get(ownerGroup);
      if (existingMeta) {
        if (
          existingMeta.ownerName.toLowerCase() !== ownerName.toLowerCase() ||
          existingMeta.assignedMembershipRole !== assignedMembershipRole ||
          existingMeta.contactEmail !== normalizedEmail ||
          existingMeta.contactPhone !== contactPhone
        ) {
          errors.push({
            row: parsed.rowNumber,
            field: 'ownerGroup',
            message:
              'Rows sharing an ownerGroup must match in ownerName, role, contactEmail, and contactPhone',
          });
          invalid = true;
        }
      } else {
        ownerGroupMeta.set(ownerGroup, {
          ownerName,
          assignedMembershipRole,
          contactEmail: normalizedEmail,
          contactPhone,
        });
      }
    }

    if (!invalid) {
      rows.push({
        rowNumber: parsed.rowNumber,
        shopNumber,
        shopName,
        ownerName,
        existingUsername,
        ownerGroup,
        assignedMembershipRole,
        roles: normalizeMembershipRoles(assignedMembershipRole, [
          'shop_owner',
          assignedMembershipRole,
        ]),
        contactEmail: normalizedEmail,
        contactPhone,
        isActive,
      });
    }
  }

  return {
    rows,
    errors,
    warnings: getCommitteeAssignmentWarnings(rows),
  };
};

module.exports = {
  REQUIRED_SHOP_HEADERS,
  ALLOWED_SHOP_HEADERS,
  SHOP_IMPORT_ROLES,
  parseShopCsv,
  normalizeShopImportRows,
};
