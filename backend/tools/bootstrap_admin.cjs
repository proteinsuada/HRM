// Run locally by a project owner after `firebase login`.
// HRM_ADMIN_PASSWORD is read from the environment and is never written to disk.
const path = require('node:path');
const toolsRoot = process.env.FIREBASE_TOOLS_ROOT ||
  path.join(process.env.APPDATA, 'npm/node_modules/firebase-tools');
const auth = require(path.join(toolsRoot, 'lib/auth'));
const project = 'hrm-datn-640d8';
const email = 'admin@hrm-datn.internal';

async function main() {
  const password = process.env.HRM_ADMIN_PASSWORD;
  if (!password || password.length < 6) throw new Error('Set HRM_ADMIN_PASSWORD (at least 6 characters).');
  const account = auth.getGlobalDefaultAccount();
  if (!account) throw new Error('Run firebase login first.');
  const token = await auth.getAccessToken(account.tokens.refresh_token, [
    'https://www.googleapis.com/auth/cloud-platform',
    'https://www.googleapis.com/auth/firebase',
  ]);
  async function request(route, method = 'GET', body) {
    const response = await fetch('https://identitytoolkit.googleapis.com/' + route, {
      method,
      headers: { Authorization: `Bearer ${token.access_token}`, 'Content-Type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined,
    });
    const data = await response.json();
    if (!response.ok) throw new Error(`${response.status}: ${data.error?.message || 'Request failed'}`);
    return data;
  }
  try {
    await request(`admin/v2/projects/${project}/config`);
  } catch (error) {
    if (!error.message.includes('CONFIGURATION_NOT_FOUND')) throw error;
    throw new Error('Enable Authentication > Email/Password in Firebase Console first. No billing changes are made by this tool.');
  }
  await request(`admin/v2/projects/${project}/config?updateMask=signIn.email,client.permissions`, 'PATCH', {
    name: `projects/${project}/config`,
    signIn: { email: { enabled: true, passwordRequired: true } },
    client: { permissions: { disabledUserSignup: true, disabledUserDeletion: true } },
  });
  const found = await request(`v1/projects/${project}/accounts:lookup`, 'POST', { email: [email] });
  if (found.users?.length) {
    throw new Error('Admin account already exists. No password or permissions were changed.');
  }
  // Create disabled first: it cannot log in before its trusted claims are set.
  const user = await request('v1/accounts:signUp', 'POST', {
    targetProjectId: project, email, password,
    displayName: 'Quản trị viên', disabled: true,
  });
  await request(`v1/projects/${project}/accounts:update`, 'POST', {
    localId: user.localId,
    disableUser: false,
    customAttributes: JSON.stringify({
      active: true, admin: true, role: 'director', regionId: 'head-office',
      regionName: 'Trụ sở', managedRegionIds: [],
    }),
  });
  console.log(`Created admin: ${email}, uid=${user.localId}. Public signup disabled.`);
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
