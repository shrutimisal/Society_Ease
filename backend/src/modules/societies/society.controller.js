const {
  validateInviteMemberInput,
  validateUpdateMemberInput,
  validateMemberListQuery,
} = require('./society.validation');
const societyService = require('./society.service');

const listMySocieties = async (req, res, next) => {
  try {
    const societies = await societyService.listUserSocieties(req.user.id);

    res.status(200).json({
      success: true,
      data: { societies },
    });
  } catch (error) {
    next(error);
  }
};

const getMySocietyMembership = async (req, res, next) => {
  try {
    res.status(200).json({
      success: true,
      data: {
        society: req.society,
        membership: req.membership,
      },
    });
  } catch (error) {
    next(error);
  }
};

const inviteMember = async (req, res, next) => {
  try {
    const input = validateInviteMemberInput(req.body);
    const result = await societyService.inviteMember({
      societyId: req.societyScope.society,
      adminUserId: req.user.id,
      ...input,
    });

    res.status(201).json({
      success: true,
      message: 'Member invitation created successfully',
      data: result,
    });
  } catch (error) {
    next(error);
  }
};

const listMembers = async (req, res, next) => {
  try {
    const filters = validateMemberListQuery(req.query);
    const members = await societyService.listSocietyMembers({
      societyId: req.societyScope.society,
      ...filters,
    });

    res.status(200).json({
      success: true,
      data: { members },
    });
  } catch (error) {
    next(error);
  }
};

const updateMember = async (req, res, next) => {
  try {
    const updates = validateUpdateMemberInput(req.body);
    const membership = await societyService.updateSocietyMember({
      societyId: req.societyScope.society,
      membershipId: req.params.membershipId,
      adminUserId: req.user.id,
      ...updates,
    });

    res.status(200).json({
      success: true,
      message: 'Membership updated successfully',
      data: { membership },
    });
  } catch (error) {
    next(error);
  }
};

module.exports = {
  listMySocieties,
  getMySocietyMembership,
  inviteMember,
  listMembers,
  updateMember,
};
