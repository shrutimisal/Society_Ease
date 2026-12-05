const normalizeUsername = (username) =>
  typeof username === 'string'
    ? username.trim().toUpperCase().replace(/[^A-Z0-9]+/g, '-').replace(/^-|-$/g, '')
    : '';

const buildUsernameBase = ({ wing, flatNumber, societyCode }) =>
  normalizeUsername(`${wing}-${flatNumber}-${societyCode}`);

const makeUniqueUsernames = (records, occupiedUsernames = new Set()) => {
  const occupied = new Set(
    [...occupiedUsernames].map((username) => normalizeUsername(username))
  );
  return records.map((record) => {
    const base = buildUsernameBase(record);
    if (!base) throw new Error('Cannot generate an empty resident username');
    let username = base;
    let suffix = 2;
    while (occupied.has(username)) {
      username = `${base}-${suffix++}`;
    }
    occupied.add(username);
    return username;
  });
};

module.exports = {
  normalizeUsername,
  buildUsernameBase,
  makeUniqueUsernames,
};
