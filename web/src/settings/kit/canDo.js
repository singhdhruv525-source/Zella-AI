// One permission check for the Settings parts (the server checks it again for every action).
export const can = (me, permission) => Boolean(me?.permissions?.includes(permission));
