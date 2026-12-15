# Firebase Authentication administration

The Flutter application signs in with Firebase Authentication. Only identities
with `active: true` and a recognized `role` in Firebase custom claims may enter
the application. The username `admin` maps to `admin@hrm-datn.internal`;
other usernames use the same internal domain. Real email addresses are accepted
unchanged. Internal addresses are identifiers and do not receive email.

## Create the first administrator

1. Enable Email/Password in the Firebase Console for `hrm-datn-640d8`.
2. Install the Firebase CLI globally and run `firebase login` as a project owner.
3. Set `HRM_ADMIN_PASSWORD` in your local environment and run
   `node backend/tools/bootstrap_admin.cjs` from the repository root.
4. Remove `HRM_ADMIN_PASSWORD` from your environment after use.

The script enables email/password authentication, disables client signup and
account deletion, and creates a disabled account before setting trusted claims
and enabling login. It refuses to change an existing administrator. It does not
enable billing or upgrade the project. `FIREBASE_TOOLS_ROOT` can override the
global Firebase CLI installation path for nonstandard installations.

The initial admin has `admin: true`, `role: director`, and `active: true`.
The director role provides the existing app's full business permissions; the
separate admin flag identifies account administrators. No admin password or
service account private key is embedded in the Flutter application.

## Provisioning subsequent employees

Use the admin employee-management screen/API after creating regions and stores.
It creates Firebase identities and directory assignments together. Employees
select a store in a region; regional managers select a region covering all its
stores. New accounts receive `employee` or `regionalManager`, never admin.
Tokens contain compact assignment keys; `/api/me` resolves current names and
store membership from the backend database. Do not let clients edit claims.

The mobile application supports sign in, persisted session restoration,
Firebase sign out, password changes with reauthentication, and reset emails for
accounts with a real mailbox. Password changes return the user to sign in.

Other HR business repositories still use the existing in-memory demo data. Before
connecting business data to a database or API, enforce `active`, role, and scope
on that server or in Firebase Security Rules using verified Firebase ID tokens.
Flutter route guards are presentation controls and do not replace server checks.
