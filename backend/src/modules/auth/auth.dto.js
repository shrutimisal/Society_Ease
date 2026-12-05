const toIdString = (value) => {
  if (!value) return null;
  if (typeof value === 'object' && value._id) {
    return String(value._id);
  }
  return String(value);
};

const toUserDTO = (user) => {
  if (!user) return null;
  return {
    id: toIdString(user._id || user.id),
    fullName: user.fullName,
    email: user.email || null,
    username: user.username || null,
    phone: user.phone || null,
    isActive: Boolean(user.isActive),
    createdAt: user.createdAt || null,
  };
};

module.exports = {
  toIdString,
  toUserDTO,
};
