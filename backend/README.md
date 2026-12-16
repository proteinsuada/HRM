# HRM backend

FastAPI provides the employee account administration API. Firebase Admin SDK
credentials stay on the backend; the Flutter client sends only its signed-in
user's Firebase ID token. Every administration endpoint verifies the token,
checks revocation and disabled status, and checks current `admin` and `active`
claims. New accounts have the `employee` or `regionalManager` role, never admin.
Regions, stores and assignments are persisted in PostgreSQL, configured by
`DATABASE_URL` in `backend/.env`. Schema changes are managed by Alembic.
Firebase identities and existing UID/region/store IDs remain unchanged.

## Run locally on Windows

From `HRM/backend`:

```powershell
# First install dependencies if the virtual environment does not exist.
python -m venv .venv
.venv/Scripts/python.exe -m pip install -r requirements.txt

# Configure PostgreSQL. Copy only if .env does not already exist.
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
# Edit DATABASE_URL in .env using your real PostgreSQL credentials.
.venv/Scripts/python.exe tools/prepare_database.py

# Log in using the Firebase CLI as a project owner, then run the API.
firebase login
./start-local.ps1
```

The API listens on `http://127.0.0.1:8000`. `start-local.ps1` opts into the
Firebase CLI credential bridge for local development. It reads and refreshes
the existing local login without storing service account keys in this repo.
It applies pending PostgreSQL migrations before starting the API. PostgreSQL
credentials stay on the backend and must never be embedded in the APK.
If the HRM API is already running on port 8000, the script reports that it is
ready and returns. An older SQLite backend must be stopped first.
If another service occupies the port, it reports the process
ID without stopping that service.

## Move existing SQLite data

Stop the old backend to avoid writes during the final copy, then run:

```powershell
.venv/Scripts/python.exe tools/prepare_database.py
.venv/Scripts/python.exe tools/migrate_sqlite.py
./start-local.ps1
```

The importer takes a consistent backup under `.runtime/backups/`, preserves the
original SQLite file, copies all regions/stores/assignments in one PostgreSQL
transaction, and compares every imported record before committing. It refuses
to overwrite a nonempty PostgreSQL database containing different records.
Re-running an identical import is safe. SQLite is used only by this import
tool, never by the running application.

If you want an isolated local PostgreSQL instance without changing an existing
Windows service, run `python tools/local_postgres.py --purpose development`.
It uses the installed PostgreSQL 18 binaries (override `POSTGRES_BIN` if needed),
listens on `127.0.0.1:5433`, requires SCRAM password authentication, and creates
a dedicated application role without superuser privileges. Its connection URL
is stored in `.runtime/postgres-development/connection.json`; set that URL in
`.env`. The startup preparation tool restarts this instance when needed.
In pgAdmin, register a separate server using host `127.0.0.1`, port `5433`,
maintenance database `hrm_datn`, and username `hrm_app`. Use the password from
the local `.env` connection URL. The installed PostgreSQL service on port 5432
is independent from this project instance.

Production should use a dedicated application/database role and a PostgreSQL
server with persistent storage and scheduled backups. Configure TLS in
`DATABASE_URL` as required by the server. Back up with `pg_dump`/your hosting
provider's backup service and verify recovery. The old SQLite backup is retained
for the initial migration; it is not a backup of subsequent PostgreSQL writes.

Run Flutter from `HRM/mobile` with `flutter run -d chrome`. The default API URL
is `http://localhost:8000` on Web and `http://10.0.2.2:8000` on the Android
emulator. An admin opens **Nhân viên → Thêm nhân viên** and enters the full name,
username, role, region, store and initial password. First create regions under
**Khu vực**, create stores under **Điểm bán**, and add each store to a region.
Employees must select a store in that region. Regional managers select a region
and automatically cover all its stores, including stores added later.
The new employee signs in
with that username and password, and can change the password under **Cá nhân**.
Creation does not change the admin's current session. The list supports loading
more pages, searching loaded accounts, and locking/unlocking employee accounts.

For a physical phone or a deployed API, configure the endpoint explicitly:

```powershell
flutter run --dart-define=HRM_API_BASE_URL=https://your-api.example.com
```

For deployment, use Application Default Credentials or
`GOOGLE_APPLICATION_CREDENTIALS` pointing to a private service account file,
set `FIREBASE_PROJECT_ID=hrm-datn-640d8`, and leave `HRM_USE_FIREBASE_CLI` unset.
Set `HRM_CORS_ORIGINS` to a comma-separated list of your frontend origins and
serve the API over HTTPS. No deployment or billing changes are made by the
local startup script.

## API

| Method | Path | Action |
|---|---|---|
| GET | `/api/admin/employees?page_token=...` | List provisioned employee accounts, 100 Firebase identities per page |
| POST | `/api/admin/employees` | Create employee/manager identity and trusted claims |
| PATCH | `/api/admin/employees/{uid}/status` | Lock or unlock an employee |
| PATCH | `/api/admin/employees/{uid}` | Edit name, username, role and assignment while preserving UID/password |
| DELETE | `/api/admin/employees/{uid}` | Delete the employee's Firebase identity and assignment |
| GET | `/api/organization` | Read regions and stores within the user's scope |
| POST | `/api/admin/regions` | Create a region |
| PATCH / DELETE | `/api/admin/regions/{id}` | Edit region name or delete an unreferenced region |
| POST | `/api/admin/stores` | Create a store, optionally assigned to a region |
| PATCH / DELETE | `/api/admin/stores/{id}` | Edit store details or delete an unreferenced store |
| PATCH | `/api/admin/stores/{id}/region` | Assign or transfer a store to a region |
| GET | `/api/employees` | Read accounts within admin/manager scope |
| GET | `/api/me` | Resolve current region/store assignment |
| GET | `/api/kpi?month=YYYY-MM` | Read monthly KPI within the user's scope |
| PATCH | `/api/kpi/plan` | Director sets monthly company total |
| PATCH | `/api/kpi/managers/{uid}` | Director allocates a manager's budget |
| PATCH | `/api/kpi/employees/{uid}` | Manager assigns an employee target in their region |

Account creation fields: `username`, `name`, `password`, `role` (`employee` or
`regionalManager`), `region_id`, `store_id` (required for employees, null for managers).
Region/store codes are unique and immutable; store membership can be changed.
Status body: `{"enabled": false}` or `{"enabled": true}`.
Employee edits use the creation fields except `password`, which is preserved.
Editing can move an employee to a different store/region or change between
employee and regional-manager roles. Region/store edits preserve immutable IDs
and codes. Their current names and memberships are resolved from PostgreSQL.

All edit/delete endpoints require admin permissions. The UI shows confirmation
before deletion. Region deletion is blocked while stores or regional managers
reference it; store deletion is blocked while employees reference it. Move
assignments or delete dependent records first. Employee deletion removes the
Firebase login and its PostgreSQL assignment; admin/self accounts are protected.
Profile and assignment edits roll back PostgreSQL and restore the old Firebase
profile if the update fails. No passwords are changed or returned by editing.
Passwords are never included in responses or stored in an application database.
Firebase rejects duplicate usernames, and accounts are created disabled until
their trusted claims have been assigned. A provisioning failure rolls back the
new identity. Locking disables Firebase login and revokes refresh tokens.

Store transfers preserve employee/store assignments. Backend authorization
resolves the current store-to-region relationship from PostgreSQL, so old managers
lose access immediately and new managers see transferred stores. Assigned
accounts fetch `/api/me` on sign in and session refresh rather than relying on
old placement data in Firebase tokens. Stores with employees cannot be left
without a region. Old accounts without directory assignments retain their
legacy login profile; new accounts require valid directory assignments.

Account management uses real Firebase identities. Organization assignments,
monthly KPI, training attendance, employee requests, private inbox notifications
and push delivery jobs are persisted in PostgreSQL. Other HR business screens
still use the existing in-memory demo repositories.

## Checks

Monthly sales KPI amounts are nonnegative whole VND, capped at 10^15. Writes
accept `{"month":"2026-12","amount":100000000}`. A director can set a monthly
total and allocate arbitrary amounts to active regional managers. Each manager
allocates only their own budget to employees at stores in their region.
Unallocated remainder is allowed. Setting an allocation to zero recalls it.
Parent totals cannot fall below existing child allocations, and the sum of
allocations cannot exceed its parent budget. Month-level transaction locks
protect these limits during concurrent requests.

Employees see only their own targets and their sources. If multiple managers
in the same region allocate to one employee, that employee sees the sum while
each manager sees only their own contribution. Months are independent.
KPI snapshots preserve recipient/store labels. Current/future KPI must be
recalled before deleting a recipient or changing their role/placement, and
before moving a store with employee KPI to another region. Historical KPI
references also prevent deletion of regions/stores. The app manages targets;
actual sales recording and completion percentages are separate business data.

```powershell
.venv/Scripts/python.exe tools/local_postgres.py --purpose test
.venv/Scripts/python.exe -m pytest -q
```

Alternatively set `TEST_DATABASE_URL` to a PostgreSQL test database. Tests use a
fresh generated schema per test and remove only that schema afterwards. They
run against actual PostgreSQL, including constraints, rollback and SQLite import
checks. The isolated test instance uses port 55432 and does not use production
data. Add migrations with `python -m alembic revision -m "describe change"`.

`tools/smoke_employees.py` exercises the local API against the real Firebase
project using `HRM_ADMIN_PASSWORD` from the environment. It creates temporary
regions, stores and employee/manager accounts; checks assignment, store transfers,
login, edit/delete, reference protection, scope and locking; and removes only
that test data in `finally`.
The initial administrator bootstrap is documented in `tools/README.md`.

## Training and notifications

In the app, open **Đào tạo**. Directors publish company-wide courses using the
plus button, and see participation by region/store with name and status filters.
Managers can confirm or undo participation only for active employees currently
assigned to their region; employees read course details and their own status.
Times are entered/displayed in Vietnam time and stored as PostgreSQL timestamptz.

`GET/POST /api/training`, `GET /api/training/{id}`, and
`PATCH /api/training/{id}/attendance/{uid}` require a verified active Firebase
account. The PATCH body is `{"attended":true}` or false. Creation requires a
stable `request_id` (16–80 letters/digits/underscores/hyphens) for idempotency.
Lists support `limit`/`offset`; the app loads additional pages on demand.
Attendance snapshots and a separate change audit survive account/store deletion.
New active employees appear in existing courses as unconfirmed. After transfers,
the current manager can manage attendance; prior confirmation evidence remains.
Director totals include archived employees whose training records were retained.

Publishing atomically creates private inbox records and push delivery jobs for
other active accounts, including employees and managers. The author's inbox is
not notified. The bell polls unread counts every 30 seconds and on resume/FCM
foreground messages. Read state is stored on the server across devices. Inbox
routes are `/api/notifications`, `/{id}/read`, and `/read-all` (PATCH for reads).

Push uses **Firebase Cloud Messaging**, with private installation registration
under `/api/notifications/devices` (POST/DELETE). There are no public topic
subscriptions. The client uses Firebase Messaging registration/onRegistered
and the backend sends to FIDs through the Admin SDK. On logout the installation
is unregistered. Changing account removes pending deliveries owned by the old
account. The background API worker checks account status before sending, drops
expired installations, and retries temporary failures up to six attempts. The
outbox survives API restarts; an FCM outage does not discard courses or inbox
notifications. Delivery is at least once; notification tags limit duplicate
display if a worker stops after sending but before committing its transaction.

For browser push, go to Firebase Console → Project settings → Cloud Messaging →
Web Push certificates → Generate key pair. Set **only the Public key** as
`FIREBASE_WEB_VAPID_KEY` in the ignored `backend/.env`, then restart the API.
Never put the private VAPID key in Flutter or commit it. The web service worker
`mobile/web/firebase-messaging-sw.js` uses the same Firebase project/SDK as the
client. Serve the app over HTTPS (localhost is allowed for development).
Tap **Thông báo → Bật thông báo đẩy** and grant browser/phone permission.
Android permission declarations and background handler are included; Android
does not need the web VAPID setting. iOS Firebase/APNs is not configured.

On a physical phone the API must also be reachable: build with
`--dart-define=HRM_API_BASE_URL=https://YOUR_API_HOST` (the default emulator
address `10.0.2.2` does not reach this PC from a physical device). Keep the API
running so new courses can be saved and pending pushes dispatched. Actual push
delivery requires a supported browser/Android device with notification permission
and a registered installation; unit tests mock FCM transport and do not send
notifications to real employees.

## Employee requests and manager alerts

Real sessions now send requests to PostgreSQL through `POST /api/requests`.
The existing five request kinds are supported: shift registration, leave,
shift change, attendance correction and overtime. A stable `submission_key`
on each form prevents network retries from creating duplicate requests or
duplicate notifications. Date/time/shift details are validated on the server;
client-supplied employee identities, status and notification recipients are
rejected. Owner, store and region are resolved from the authenticated account.

When an employee submits a request, all active regional managers currently
responsible for that region receive a private **Đơn từ mới cần duyệt** inbox
notification. Request alerts are in-app only, even on devices registered for
push; no FCM delivery jobs are created for requests. The inbox entry opens
`/requests/detail/{id}` directly. Notification bodies contain the
employee name, request type and store; the private reason is shown only after
the server authorizes access to request detail.

`GET /api/requests` lists the caller's own requests. With `?approvals=true`,
regional managers see requests for their assigned regions and directors see
all requests. Lists support `limit`/`offset`. `GET /api/requests/{id}` checks
ownership or approval scope. `PATCH /api/requests/{id}/review` accepts
`{"approve":true,"note":""}` or false with a rejection reason of at least five
characters. Self approval is forbidden. A row lock ensures only one reviewer
can process a pending request. Reviewing marks the associated alerts read for
all recipients. Inbox reads recheck the manager's current role/region so stale
permissions cannot expose requests. Migration `0005_request_in_app_only`
cancels pending request pushes from earlier versions while keeping inbox
records and training deliveries. The worker also discards any legacy request
delivery that remains queued. Training push notifications retain their existing behavior.

The request retains the store/region snapshot from submission for review and
history. If no active manager is assigned to that region, the request is still
saved and visible in the director's approval list. Manager/director submissions
remain supported, but this change sends new-request alerts for employee
submissions only. The saved approval status is authoritative; backend integration
with work schedules and attendance records is separate.

The demo session keeps its in-memory workflow. In a real session, the app polls
request lists every 30 seconds and reloads on resume. To test across accounts,
sign into an employee account and a manager account on separate browsers/devices,
open the manager's inbox, and submit a new employee request. No device push
permission is required for request alerts. Tests use
isolated PostgreSQL schemas and mock FCM delivery rather than notifying real
employees.
