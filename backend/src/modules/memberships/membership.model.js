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
    shops: {
      type: [
        {
          type: mongoose.Schema.Types.ObjectId,
          ref: 'Shop',
        },
      ],
      default: [],
    },
    role: {
      type: String,
      required: [true, 'Membership role is required'],
      enum: {
        values: ['resident', 'shop_owner', 'treasurer', 'secretary', 'admin'],
        message: '{VALUE} is not a valid membership role',
      },
      default: 'resident',
    },
    roles: {
      type: [
        {
          type: String,
          enum: ['resident', 'shop_owner', 'treasurer', 'secretary', 'admin'],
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
// Shop owner lookup and one designated membership per shop within a society.
membershipSchema.index({ shops: 1, status: 1 });
membershipSchema.index(
  { society: 1, shops: 1 },
  {
    unique: true,
    partialFilterExpression: { shops: { $type: 'objectId' } },
    name: 'one_membership_per_shop',
  }
);

// Prevent altering user or society tenant binding after creation
protectImmutableFields(membershipSchema, ['user', 'society'], 'Membership');

const extractQueryShopIds = (update = {}) => {
  const candidates = [];
  const collect = (value) => {
    if (Array.isArray(value)) {
      for (const item of value) collect(item);
      return;
    }
    if (value && typeof value === 'object' && Array.isArray(value.$each)) {
      for (const item of value.$each) collect(item);
      return;
    }
    if (value) {
      candidates.push(String(value._id || value));
    }
  };

  if (update.shops !== undefined) collect(update.shops);
  if (update.$set && update.$set.shops !== undefined) collect(update.$set.shops);
  if (update.$push && update.$push.shops !== undefined) collect(update.$push.shops);
  if (update.$addToSet && update.$addToSet.shops !== undefined) {
    collect(update.$addToSet.shops);
  }
  return [...new Set(candidates)];
};

// Schema-level self-assignment, ownership, and role/unit validation
membershipSchema.pre('validate', async function () {
  if (this.approvedBy && this.user && this.approvedBy.equals(this.user)) {
    this.invalidate('approvedBy', 'Users cannot approve their own membership');
  }

  if (
    this.flat &&
    typeof this.flat === 'object' &&
    this.flat.society &&
    this.society &&
    String(this.flat.society._id || this.flat.society) !== String(this.society)
  ) {
    this.invalidate(
      'flat',
      'Assigned flat must belong to the membership society'
    );
  }

  const FlatModel = mongoose.models.Flat;
  if (
    FlatModel &&
    this.flat &&
    this.society &&
    (this.isNew || this.isModified('flat')) &&
    (mongoose.connection.readyState === 1 || Boolean(FlatModel.findOne?.mock))
  ) {
    const flatId = String(this.flat?._id || this.flat);
    const session = typeof this.$session === 'function' ? this.$session() : null;
    const flatQuery = FlatModel.findOne({ _id: flatId, society: this.society });
    const matchedFlat = await (session && typeof flatQuery?.session === 'function'
      ? flatQuery.session(session)
      : flatQuery);
    if (!matchedFlat) {
      this.invalidate(
        'flat',
        'Assigned flat must exist and belong to the membership society'
      );
    }
  }

  const rawShops = Array.isArray(this.shops) ? [...this.shops] : [];
  const hasCrossSocietyPopulatedShop = rawShops.some(
    (shop) =>
      shop &&
      typeof shop === 'object' &&
      shop.society &&
      this.society &&
      String(shop.society._id || shop.society) !== String(this.society)
  );
  if (hasCrossSocietyPopulatedShop) {
    this.invalidate(
      'shops',
      'All assigned shops must belong to the membership society'
    );
  }

  if (Array.isArray(this.shops)) {
    const seenShops = new Set();
    this.shops = this.shops.filter((shopId) => {
      if (!shopId) return false;
      const key = String(shopId._id || shopId);
      if (seenShops.has(key)) return false;
      seenShops.add(key);
      return true;
    });
  }

  const ShopModel = mongoose.models.Shop;
  if (
    !hasCrossSocietyPopulatedShop &&
    ShopModel &&
    Array.isArray(this.shops) &&
    this.shops.length > 0 &&
    this.society &&
    (this.isNew || this.isModified('shops')) &&
    (mongoose.connection.readyState === 1 || Boolean(ShopModel.find?.mock))
  ) {
    const shopIds = this.shops.map((shop) => String(shop?._id || shop));
    const session = typeof this.$session === 'function' ? this.$session() : null;
    const query = ShopModel.find({
      _id: { $in: shopIds },
      society: this.society,
    });
    const matchingShops = await (session && typeof query?.session === 'function'
      ? query.session(session)
      : query);
    if (!Array.isArray(matchingShops) || matchingShops.length !== shopIds.length) {
      this.invalidate(
        'shops',
        'All assigned shops must exist and belong to the membership society'
      );
    }
  }

  const extraRoles = Array.isArray(this.roles) ? [...this.roles] : [];
  this.roles = normalizeMembershipRoles(this.role, extraRoles);
  if (!this.roles.includes(this.role)) {
    this.role = getPrimaryMembershipRole(this.roles);
  }

  const hasResidentRole = this.roles.includes('resident');
  const hasShopOwnerRole = this.roles.includes('shop_owner');
  const hasPrivilegedRole = this.roles.some((r) => PRIVILEGED_ROLES.includes(r));
  const hasShops = Array.isArray(this.shops) && this.shops.length > 0;
  const hasFlat = Boolean(this.flat);

  if (
    !this.isNew &&
    this.status === 'suspended' &&
    ((this.isModified('flat') && hasFlat) || (this.isModified('shops') && hasShops))
  ) {
    this.invalidate(
      'status',
      'Suspended memberships cannot be used to attach units'
    );
  }
  if (hasShopOwnerRole && !hasResidentRole && hasFlat) {
    this.invalidate(
      'flat',
      'Shop-only memberships without the resident role cannot retain a flat association'
    );
  }
  if (
    hasShopOwnerRole &&
    !hasShops &&
    !(this.$locals && this.$locals.selfService === true)
  ) {
    this.invalidate(
      'shops',
      'Memberships with the shop_owner role must be assigned at least one shop'
    );
  }
  if (
    hasResidentRole &&
    !hasFlat &&
    (hasShops || !hasPrivilegedRole || this.role === 'resident')
  ) {
    this.invalidate(
      'flat',
      hasShops
        ? 'Memberships combining resident and shop ownership must include a residential flat'
        : 'Resident membership requires a valid residential flat'
    );
  }

  if (this.isNew && this.$locals && this.$locals.selfService === true) {
    if (!SELF_ASSIGNABLE_ROLES.includes(this.role)) {
      this.invalidate('role', 'Users cannot self-assign privileged roles');
    }
    if (this.roles.some((role) => !SELF_ASSIGNABLE_ROLES.includes(role))) {
      this.invalidate('roles', 'Users cannot self-assign privileged roles');
    }
    if (Array.isArray(this.shops) && this.shops.length > 0) {
      this.invalidate(
        'shops',
        'Self-service membership creation cannot include shop associations'
      );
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
    const shopsChanged = this.isModified('shops');
    const activated = this.isModified('status') && this.status === 'active';

    if (roleChanged || rolesChanged || shopsChanged || activated) {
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
  membershipSchema.pre(hook, async function () {
    const update = this.getUpdate();
    const filter = this.getFilter ? this.getFilter() : {};
    const options = this.getOptions ? this.getOptions() : {};
    const { paths } = extractUpdatePaths(update);

    const authFields = [
      'role',
      'roles',
      'flat',
      'shops',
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
    const flatUpdate = getUpdateFieldValue(update, 'flat');
    const touchesFlat =
      paths.some((path) => path === 'flat' || path.startsWith('flat.')) &&
      (!flatUpdate.present || Boolean(flatUpdate.value));
    const touchesShops = paths.some(
      (path) => path === 'shops' || path.startsWith('shops.')
    );
    const updatedShopIds = touchesShops ? extractQueryShopIds(update) : [];

    if (
      filter.status === 'suspended' &&
      ((statusUpdate.present && statusUpdate.value === 'active') ||
        touchesFlat ||
        updatedShopIds.length > 0)
    ) {
      throw new Error(
        'Suspended memberships cannot be used to activate or attach units'
      );
    }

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
        path.startsWith('roles.') ||
        path === 'shops' ||
        path.startsWith('shops.')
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

    const ShopModel = mongoose.models.Shop;
    if (
      touchesShops &&
      ShopModel &&
      (mongoose.connection.readyState === 1 || Boolean(ShopModel.find?.mock))
    ) {
      if (updatedShopIds.length > 0) {
        const session = options.session || null;
        let targetSociety = filter.society || null;
        if (!targetSociety && this.model) {
          const existingQuery = this.model.findOne(filter).select('society');
          const existing = await (session && typeof existingQuery?.session === 'function'
            ? existingQuery.session(session)
            : existingQuery);
          targetSociety = existing?.society || null;
        }
        if (!targetSociety) {
          throw new Error(
            'Society scope is required when assigning shops to a membership'
          );
        }
        const shopQuery = ShopModel.find({
          _id: { $in: updatedShopIds },
          society: targetSociety,
        });
        const matchingShops = await (session && typeof shopQuery?.session === 'function'
          ? shopQuery.session(session)
          : shopQuery);
        if (!Array.isArray(matchingShops) || matchingShops.length !== updatedShopIds.length) {
          throw new Error(
            'All assigned shops must exist and belong to the membership society'
          );
        }
      }
    }

    const FlatModel = mongoose.models.Flat;
    if (
      touchesFlat &&
      flatUpdate.present &&
      flatUpdate.value &&
      FlatModel &&
      (mongoose.connection.readyState === 1 || Boolean(FlatModel.findOne?.mock))
    ) {
      const session = options.session || null;
      let targetSociety = filter.society || null;
      if (!targetSociety && this.model) {
        const existingQuery = this.model.findOne(filter).select('society');
        const existing = await (session && typeof existingQuery?.session === 'function'
          ? existingQuery.session(session)
          : existingQuery);
        targetSociety = existing?.society || null;
      }
      if (!targetSociety) {
        throw new Error(
          'Society scope is required when assigning a flat to a membership'
        );
      }
      const flatQuery = FlatModel.findOne({
        _id: flatUpdate.value,
        society: targetSociety,
      });
      const matchedFlat = await (session && typeof flatQuery?.session === 'function'
        ? flatQuery.session(session)
        : flatQuery);
      if (!matchedFlat) {
        throw new Error(
          'Assigned flat must exist and belong to the membership society'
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
