const adminService = require('./admin.service');
const {
  validateCreateSocietyInput,
  validateSocietyActivationCodeInput,
  validateSocietyId,
  validateProfileId,
  validateCsvInput,
  validateImportCsvInput,
  validateUsernameInput,
  validateShopInput,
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

const updateSocietyActivationCode = async (req, res, next) => {
  try {
    const activation = await adminService.updateSocietyActivationCode({
      societyId: validateSocietyId(req.params.societyId),
      actorId: req.user.id,
      input: validateSocietyActivationCodeInput(req.body),
    });
    res.status(200).json({
      success: true,
      message: 'Society activation code configuration updated',
      data: { activation },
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

const previewShops = async (req, res, next) => {
  try {
    const result = await adminService.previewShopsCsv({
      societyId: validateSocietyId(req.params.societyId),
      csvText: validateCsvInput(req.body),
    });
    res.status(200).json({ success: true, data: result });
  } catch (error) {
    next(error);
  }
};

const importShops = async (req, res, next) => {
  try {
    const { csv, confirmCommitteeRoleWarnings } = validateImportCsvInput(
      req.body
    );
    const result = await adminService.importShopsCsv({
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
        message: 'Shop import validation failed; no records were saved',
        data: result,
      });
    }
    return res.status(201).json({
      success: true,
      message: 'Shop and owner records imported',
      data: result,
    });
  } catch (error) {
    return next(error);
  }
};

const createShop = async (req, res, next) => {
  try {
    const result = await adminService.createAdminShop({
      societyId: validateSocietyId(req.params.societyId),
      actorId: req.user.id,
      input: validateShopInput(req.body),
    });
    res.status(201).json({
      success: true,
      message: 'Shop created successfully',
      data: result,
    });
  } catch (error) {
    next(error);
  }
};

const listShopAccounts = async (req, res, next) => {
  try {
    const accounts = await adminService.listShopAccounts({
      societyId: validateSocietyId(req.params.societyId),
    });
    res.status(200).json({ success: true, data: { accounts } });
  } catch (error) {
    next(error);
  }
};

const correctShopUsername = async (req, res, next) => {
  try {
    const result = await adminService.correctShopUsername({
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
  updateSocietyActivationCode,
  previewFlats,
  importFlats,
  listResidentAccounts,
  correctUsername,
  previewShops,
  importShops,
  createShop,
  listShopAccounts,
  correctShopUsername,
};
