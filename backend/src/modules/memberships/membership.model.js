const mongoose = require('mongoose');
const {
  protectImmutableFields,
  extractUpdatePaths,
  getUpdateFieldValue,
} = require('../../utils/schemaGuards');
const {
  SELF_ASSIGNABLE_ROLES,
  PRIVILEGED_ROLES,
  normalizeMembershipRoles,
  getPrimaryMembershipRole,
} = require('./membership.roles');


const membershipSchema = new mongoose.Schema(
  {
    user: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: [true, 'User reference is required'],
      immutable: true,
    },
    society: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Society',
      required: [true, 'Society reference is required'],
      immutable: true,
    },
    flat: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Flat',
      default: null,
    },
    role: {
      type: String,
      required: [true, 'Membership role is required'],
      enum: {
        values: ['resident', 'treasurer', 'secretary', 'admin'],
        message: '{VALUE} is not a valid membership role',
      },
      default: 'resident',
    },
    roles: {
      type: [
        {
          type: String,
          enum: ['resident', 'treasurer', 'secretary', 'admin'],
        },
      ],
      default: [],
    },
    status: {
      type: String,
      required: [true, 'Membership status is required'],
      enum: {
        values: ['invited', 'active', 'suspended'],
        message: '{VALUE} is not a valid membership status',
      },
      default: 'invited',
    },
    invitedBy: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      default: null,
    },
    approvedBy: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      default: null,
    },
    activatedAt: {
      type: Date,
      default: null,
    },
  },
  {
    timestamps: true,
  }
);

// Compound unique index on user + society
membershipSchema.index({ user: 1, society: 1 }, { unique: true });

// Society member roster and role/status filtering
membershipSchema.index({ society: 1, status: 1, role: 1 });

// Flat resident lookup
membershipSchema.index({ flat: 1, status: 1 });
// One designated resident account per flat, regardless of membership status.
membershipSchema.index(
  { society: 1, flat: 1 },
  {
    unique: true,
    partialFilterExpression: { flat: { $type: 'objectId' } },
    name: 'one_membership_per_flat',
  }
);

// Prevent altering user or society tenant binding after creation
protectImmutableFields(membershipSchema, ['user', 'society'], 'Membership');

// Schema-level self-assignment and self-approval validation
membershipSchema.pre('validate', function () {
  if (this.approvedBy && this.user && this.approvedBy.equals(this.user)) {
    this.invalidate('approvedBy', 'Users cannot approve their own membership');
  }

  if (this.invitedBy && this.user && this.invitedBy.equals(this.user)) {
    this.invalidate('invitedBy', 'Users cannot invite themselves');
  }

  this.roles = normalizeMembershipRoles(this.role, this.roles);
  if (!this.roles.includes(this.role)) {
    this.role = getPrimaryMembershipRole(this.roles);
  }

  if (this.isNew && this.$locals && this.$locals.selfService === true) {
    if (!SELF_ASSIGNABLE_ROLES.includes(this.role)) {
      this.invalidate('role', 'Users cannot self-assign privileged roles');
    }
    if (this.roles.some((role) => !SELF_ASSIGNABLE_ROLES.includes(role))) {
      this.invalidate('roles', 'Users cannot self-assign privileged roles');
    }
    if (this.status !== 'invited') {
      this.invalidate('status', 'Users cannot self-activate memberships');
    }
    if (this.approvedBy) {
      this.invalidate(
        'approvedBy',
        'Self-service membership creation cannot include approval'
      );
    }
  }
});

// Enforce authorized context on post-creation role escalation or activation
membershipSchema.pre('save', function () {
  if (!this.isNew) {
    const roleChanged = this.isModified('role');
    const rolesChanged = this.isModified('roles');
    const activated = this.isModified('status') && this.status === 'active';

    if (roleChanged || rolesChanged || activated) {
      const hasDistinctApprover =
        Boolean(this.approvedBy) &&
        Boolean(this.user) &&
        !this.approvedBy.equals(this.user);
      const isAuthorized = Boolean(
        this.$locals && this.$locals.authorizedOperation === true
      );

      if (!hasDistinctApprover && !isAuthorized) {
        throw new Error(
          'Membership activation and role assignment require an authorized backend operation'
        );
      }
    }
  }

  if (this.status === 'active' && !this.activatedAt) {
    this.activatedAt = new Date();
  }
});

// Prevent query-update bypasses for membership activation and role escalation
for (const hook of ['findOneAndUpdate', 'updateOne', 'updateMany']) {
  membershipSchema.pre(hook, function () {
    const update = this.getUpdate();
    const filter = this.getFilter ? this.getFilter() : {};
    const options = this.getOptions ? this.getOptions() : {};
    const { paths } = extractUpdatePaths(update);

    const authFields = [
      'role',
      'roles',
      'status',
      'approvedBy',
      'activatedAt',
    ];
    const touchesAuthFields = paths.some((path) =>
      authFields.some(
        (field) =>
          path === field ||
          path.startsWith(`${field}.`) ||
          field.startsWith(`${path}.`)
      )
    );

    if (!touchesAuthFields) {
      return;
    }

    if (hook === 'updateMany') {
      throw new Error(
        'Bulk membership role or status updates via updateMany are not permitted'
      );
    }

    const statusUpdate = getUpdateFieldValue(update, 'status');
    const approvedByUpdate = getUpdateFieldValue(update, 'approvedBy');

    if (
      approvedByUpdate.present &&
      approvedByUpdate.value &&
      filter.user &&
      String(approvedByUpdate.value) === String(filter.user)
    ) {
      throw new Error('Users cannot approve their own membership');
    }

    const isActivating = statusUpdate.present && statusUpdate.value === 'active';
    const isAssigningRole = paths.some(
      (path) =>
        path === 'role' ||
        path.startsWith('role.') ||
        path === 'roles' ||
        path.startsWith('roles.')
    );

    if (isActivating || isAssigningRole) {
      const hasDistinctApprover =
        approvedByUpdate.present &&
        Boolean(approvedByUpdate.value) &&
        (!filter.user || String(approvedByUpdate.value) !== String(filter.user));
      const isAuthorized = options.authorizedOperation === true;

      if (!hasDistinctApprover && !isAuthorized) {
        throw new Error(
          'Membership activation and role assignment require an authorized backend operation'
        );
      }
    }
  });
}

/**
 * Safe builder for user-initiated membership requests.
 * Forces role to "resident" and status to "invited", ignoring any privileged inputs.
 */
membershipSchema.statics.createSelfSignup = function ({
  user,
  society,
  flat = null,
}) {
  const doc = new this({
    user,
    society,
    flat,
    role: 'resident',
    status: 'invited',
  });
  doc.$locals.selfService = true;
  return doc;
};

const Membership = mongoose.model('Membership', membershipSchema);
Membership.SELF_ASSIGNABLE_ROLES = SELF_ASSIGNABLE_ROLES;
Membership.PRIVILEGED_ROLES = PRIVILEGED_ROLES;

module.exports = Membership;
