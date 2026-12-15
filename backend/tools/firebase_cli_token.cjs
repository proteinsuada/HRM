// Private local-development bridge. Its stdout is consumed only by the backend.
const path = require('node:path');
const root = process.env.FIREBASE_TOOLS_ROOT || path.join(process.env.APPDATA, 'npm/node_modules/firebase-tools');
const auth = require(path.join(root, 'lib/auth'));
(async () => {
  const account = auth.getGlobalDefaultAccount();
  if (!account) throw new Error('Run firebase login first.');
  const result = await auth.getAccessToken(account.tokens.refresh_token, [
    'https://www.googleapis.com/auth/cloud-platform', 'https://www.googleapis.com/auth/firebase',
  ]);
  process.stdout.write(JSON.stringify({token: result.access_token, expires_in: result.expires_in || 3600}));
})().catch(() => { process.stderr.write('Firebase CLI authentication unavailable.'); process.exitCode = 1; });
