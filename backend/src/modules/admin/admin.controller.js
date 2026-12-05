const adminService = require('./admin.service');
const {
  validateCreateSocietyInput,
  validateSocietyId,
  validateProfileId,
  validateCsvInput,
  validateImportCsvInput,
  validateUsernameInput,
} = require('./admin.validation');
const AppError = require('../../utils/appError');
const { toSocietyDTO } = require('../societies/society.dto');

const createSociety = async (req, res, next) => {
  try {
    const society = await adminService.createSociety({
      actorId: req.user.id,
      input: validateCreateSocietyInput(req.body),
    });
    res.status(201).json({
      success: true,
      data: { society: toSocietyDTO(society) },
    });
  } catch (error) {
    next(error);
  }
};

const previewFlats = async (req, res, next) => {
  try {
    const result = await adminService.previewFlatsCsv({
      societyId: validateSocietyId(req.params.societyId),
      csvText: validateCsvInput(req.body),
    });
    res.status(200).json({ success: true, data: result });
  } catch (error) {
    next(error);
  }
};

const importFlats = async (req, res, next) => {
  try {
    const { csv, confirmCommitteeRoleWarnings } = validateImportCsvInput(
      req.body
    );
    const result = await adminService.importFlatsCsv({
      societyId: validateSocietyId(req.params.societyId),
      actorId: req.user.id,
      csvText: csv,
      confirmCommitteeRoleWarnings,
    });
    if (result.requiresRoleWarningConfirmation) {
      return res.status(409).json({
        success: false,
        message: 'Review committee-role warnings and explicitly confirm the import',
        data: result,
      });
    }
    if (!result.imported) {
      return res.status(422).json({
        success: false,
        message: 'Import validation failed; no records were saved',
        data: result,
      });
    }
    return res.status(201).json({
      success: true,
      message: 'Flat and resident records imported',
      data: result,
    });
  } catch (error) {
    return next(error);
  }
};

const listResidentAccounts = async (req, res, next) => {
  try {
    const accounts = await adminService.listResidentAccounts({
      societyId: validateSocietyId(req.params.societyId),
    });
    res.status(200).json({ success: true, data: { accounts } });
  } catch (error) {
    next(error);
  }
};

const issueInvitation = async (req, res, next) => {
  try {
    const result = await adminService.issueResidentInvitation({
      societyId: validateSocietyId(req.params.societyId),
      profileId: validateProfileId(req.params.profileId),
      actorId: req.user.id,
    });
    res.set('Cache-Control', 'no-store');
    res.status(201).json({
      success: true,
      message: 'Invitation generated. Copy and distribute it securely; it will not be shown again.',
      data: { invitation: result },
    });
  } catch (error) {
    next(error);
  }
};

const revokeInvitation = async (req, res, next) => {
  try {
    if (req.body && Object.keys(req.body).length) {
      throw new AppError('Request body must be empty', 400);
    }
    const result = await adminService.revokeResidentInvitation({
      societyId: validateSocietyId(req.params.societyId),
      profileId: validateProfileId(req.params.profileId),
      actorId: req.user.id,
    });
    res.status(200).json({
      success: true,
      message: 'Invitation revoked',
      data: { invitation: result },
    });
  } catch (error) {
    next(error);
  }
};

const correctUsername = async (req, res, next) => {
  try {
    const result = await adminService.correctResidentUsername({
      societyId: validateSocietyId(req.params.societyId),
      profileId: validateProfileId(req.params.profileId),
      actorId: req.user.id,
      username: validateUsernameInput(req.body),
    });
    res.status(200).json({
      success: true,
      message: 'Assigned username updated',
      data: { account: result },
    });
  } catch (error) {
    next(error);
  }
};

module.exports = {
  createSociety,
  previewFlats,
  importFlats,
  listResidentAccounts,
  issueInvitation,
  revokeInvitation,
  correctUsername,
};
