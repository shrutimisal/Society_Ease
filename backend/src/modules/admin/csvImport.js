const REQUIRED_HEADERS = ['wing', 'flatNumber', 'residentName', 'areaSqFt'];
const { normalizeMembershipRoles } = require('../memberships/membership.roles');
const COMMITTEE_IMPORT_ROLES = Object.freeze([
  'resident',
  'treasurer',
  'secretary',
]);
const ALLOWED_HEADERS = new Set([
  ...REQUIRED_HEADERS,
  'role',
  'ownerName',
  'areaSqFt',
  'flatType',
  'parkingNumber',
  'parkingDetails',
  'contactEmail',
  'contactPhone',
]);

const normalizeImportRole = (value) => {
  const role = typeof value === 'string' ? value.trim().toLowerCase() : '';
  return role || 'resident';
};

const getCommitteeAssignmentWarnings = (rows, existingRoles = []) => {
  const warnings = [];
  for (const role of ['treasurer', 'secretary']) {
    const assignedRows = rows.filter(
      (row) => row.assignedMembershipRole === role
    );
    const existingCount = existingRoles.filter(
      (existingRole) => existingRole === role
    ).length;
    if (existingCount + assignedRows.length > 1) {
      const title = role[0].toUpperCase() + role.slice(1);
      warnings.push({
        field: 'role',
        role,
        existingAssignments: existingCount,
        importRows: assignedRows.map((row) => row.rowNumber),
        message:
          `Multiple ${title} assignments would exist in this society ` +
          `(${existingCount} existing, ${assignedRows.length} in this import); ` +
          'review the assignments before confirming the import',
      });
    }
  }
  return warnings;
};

const parseCsv = (
  source,
  {
    requiredHeaders = REQUIRED_HEADERS,
    allowedHeaders = ALLOWED_HEADERS,
  } = {}
) => {
  if (typeof source !== 'string' || source.length === 0 || source.length > 1_000_000) {
    throw new Error('CSV content must be a non-empty string under 1 MB');
  }

  const rows = [];
  let row = [];
  let field = '';
  let quoted = false;
  for (let index = 0; index < source.length; index += 1) {
    const character = source[index];
    if (quoted) {
      if (character === '"' && source[index + 1] === '"') {
        field += '"';
        index += 1;
      } else if (character === '"') {
        quoted = false;
      } else {
        field += character;
      }
    } else if (character === '"' && field.length === 0) {
      quoted = true;
    } else if (character === ',') {
      row.push(field);
      field = '';
    } else if (character === '\n' || character === '\r') {
      if (character === '\r' && source[index + 1] === '\n') index += 1;
      row.push(field);
      field = '';
      if (row.some((cell) => cell.trim() !== '')) rows.push(row);
      row = [];
    } else {
      field += character;
    }
  }
  if (quoted) throw new Error('CSV contains an unclosed quoted field');
  row.push(field);
  if (row.some((cell) => cell.trim() !== '')) rows.push(row);
  if (rows.length < 2) throw new Error('CSV must include headers and at least one data row');

  const headers = rows[0].map((header) => header.trim());
  if (new Set(headers).size !== headers.length) {
    throw new Error('CSV contains duplicate column headers');
  }
  const missing = requiredHeaders.filter((header) => !headers.includes(header));
  const unknown = headers.filter((header) => !allowedHeaders.has(header));
  if (missing.length || unknown.length) {
    throw new Error(
      [
        missing.length ? `Missing required columns: ${missing.join(', ')}` : null,
        unknown.length ? `Unknown columns: ${unknown.join(', ')}` : null,
      ]
        .filter(Boolean)
        .join('. ')
    );
  }

  return rows.slice(1).map((cells, rowIndex) => {
    if (cells.length !== headers.length) {
      return {
        rowNumber: rowIndex + 2,
        invalidColumnCount: true,
        data: null,
      };
    }
    return {
      rowNumber: rowIndex + 2,
      invalidColumnCount: false,
      data: Object.fromEntries(
        headers.map((header, index) => [header, cells[index].trim()])
      ),
    };
  });
};

const jsonResidentsToCsv = (source) => {
  if (
    typeof source !== 'string' ||
    source.length === 0 ||
    source.length > 1_000_000
  ) {
    throw new Error('JSON resident data must be a non-empty string under 1 MB');
  }

  let records;
  try {
    records = JSON.parse(source);
  } catch {
    throw new Error('JSON resident data is not valid JSON');
  }
  if (!Array.isArray(records) || records.length === 0) {
    throw new Error('JSON resident data must be a non-empty array of flat records');
  }

  const headers = [...REQUIRED_HEADERS, ...ALLOWED_HEADERS].filter(
    (header, index, list) => list.indexOf(header) === index
  );
  const toCsvCell = (value) => `"${String(value ?? '').replace(/"/g, '""')}"`;
  const lines = [headers.map(toCsvCell).join(',')];

  records.forEach((record, index) => {
    if (!record || typeof record !== 'object' || Array.isArray(record)) {
      throw new Error(`JSON record ${index + 1} must be an object`);
    }
    const unknownFields = Object.keys(record).filter(
      (field) => !ALLOWED_HEADERS.has(field)
    );
    if (unknownFields.length) {
      throw new Error(
        `JSON record ${index + 1} has unsupported field(s): ${unknownFields.join(', ')}`
      );
    }
    for (const [field, value] of Object.entries(record)) {
      if (
        value !== null &&
        typeof value !== 'string' &&
        typeof value !== 'number'
      ) {
        throw new Error(
          `JSON record ${index + 1} field "${field}" must be a string, number, or null`
        );
      }
      if (typeof value === 'number' && !Number.isFinite(value)) {
        throw new Error(`JSON record ${index + 1} field "${field}" must be finite`);
      }
    }
    lines.push(headers.map((header) => toCsvCell(record[header])).join(','));
  });

  const csv = lines.join('\n');
  if (csv.length > 1_000_000) {
    throw new Error('Converted JSON resident data exceeds the 1 MB import limit');
  }
  return csv;
};

const normalizeImportRows = (parsedRows, configuredWings) => {
  const seen = new Set();
  const errors = [];
  const rows = [];
  const allowedWings = new Set(configuredWings.map((wing) => wing.toUpperCase()));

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
    const wing = raw.wing.trim();
    const flatNumber = raw.flatNumber.trim();
    const residentName = raw.residentName.trim();
    const assignedMembershipRole = normalizeImportRole(raw.role);
    const identity = `${wing.toUpperCase()}\u0000${flatNumber.toUpperCase()}`;
    let invalid = false;

    if (!wing || !allowedWings.has(wing.toUpperCase())) {
      errors.push({ row: parsed.rowNumber, field: 'wing', message: 'Wing is not configured for this society' });
      invalid = true;
    }
    if (!flatNumber || flatNumber.length > 30) {
      errors.push({ row: parsed.rowNumber, field: 'flatNumber', message: 'Flat number is required and must be at most 30 characters' });
      invalid = true;
    }
    if (!residentName || residentName.length > 100) {
      errors.push({ row: parsed.rowNumber, field: 'residentName', message: 'Resident name is required and must be at most 100 characters' });
      invalid = true;
    }
    if (!COMMITTEE_IMPORT_ROLES.includes(assignedMembershipRole)) {
      errors.push({
        row: parsed.rowNumber,
        field: 'role',
        message: 'Role must be Resident, Treasurer, or Secretary',
      });
      invalid = true;
    }
    if (seen.has(identity)) {
      errors.push({ row: parsed.rowNumber, field: 'flatNumber', message: 'Duplicate wing and flat number in this import' });
      invalid = true;
    }
    seen.add(identity);

    const areaSqFt = Number(raw.areaSqFt);
    if (!raw.areaSqFt || !Number.isFinite(areaSqFt) || areaSqFt <= 0) {
      errors.push({
        row: parsed.rowNumber,
        field: 'areaSqFt',
        message: 'Area is required and must be a positive number',
      });
      invalid = true;
    }
    const contactEmail = raw.contactEmail || null;
    if (contactEmail && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(contactEmail)) {
      errors.push({ row: parsed.rowNumber, field: 'contactEmail', message: 'Contact email is invalid' });
      invalid = true;
    }
    const contactPhone = raw.contactPhone || null;
    if (contactPhone && !/^[+\d\s()-]{7,20}$/.test(contactPhone)) {
      errors.push({ row: parsed.rowNumber, field: 'contactPhone', message: 'Contact phone is invalid' });
      invalid = true;
    }
    if (!invalid) {
      rows.push({
        rowNumber: parsed.rowNumber,
        wing,
        flatNumber,
        residentName,
        assignedMembershipRole,
        roles: normalizeMembershipRoles(assignedMembershipRole, [
          assignedMembershipRole,
        ]),
        ownerName: raw.ownerName || null,
        areaSqFt,
        flatType: raw.flatType || null,
        parkingNumber: raw.parkingNumber || null,
        parkingDetails: raw.parkingDetails || null,
        contactEmail: contactEmail ? contactEmail.toLowerCase() : null,
        contactPhone,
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
  COMMITTEE_IMPORT_ROLES,
  parseCsv,
  jsonResidentsToCsv,
  normalizeImportRows,
  getCommitteeAssignmentWarnings,
};
