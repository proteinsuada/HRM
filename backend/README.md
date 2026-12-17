# HRM backend

GPS and face attendance setup, operating rules, biometric backup and limitations:
[Chấm công GPS và khuôn mặt](../mobile/docs/ATTENDANCE.md).

Regional managers use the Android attendance flow with the same live camera,
GPS accuracy, freshness and server-time checks as staff. Directors configure
**Văn phòng & lịch quản lý** from Home: separate offices with map coordinates,
radius and explicit manager grants, weekly schedules with an effective date,
and individual day overrides/days off. No manager schedule or office is seeded.
Managers may also attend at any currently assigned regional store with GPS,
without granting each store individually. Entry and exit may be at different
eligible locations in the same shift; both location snapshots are retained.
Directors verify manager face enrollment and approve manager requests; managers
cannot approve their own or another manager's identity or requests. Managers
see their own and their regional employees' timesheets. Payroll rules are unchanged.

Migration `0015_manager_attendance` adds offices/grants, versioned weekly manager
schedules, day overrides and separate punch location snapshots. Existing staff
attendance fields and evidence remain intact. Director configuration endpoints
are under `/api/attendance/management`; `/api/attendance/resolve-location` returns
the caller's current permitted locations matching the submitted challenge/GPS.

Photo report workflow and combined database/image backup instructions:
[Báo cáo hình ảnh](../mobile/docs/REPORTS.md).

FastAPI provides the employee account administration API. Firebase Admin SDK
credentials stay on the backend; the Flutter client sends only its signed-in
user's Firebase ID token. Every administration endpoint verifies the token,
checks revocation and disabled status, and checks current `admin` and `active`
claims. New accounts have the `employee` or `regionalManager` role, never admin.
Regions, stores and assignments are persisted in PostgreSQL, configured by
`DATABASE_URL` in `backend/.env`. Schema changes are managed by Alembic.
Firebase identities and existing UID/region/store IDs remain unchanged.

Employee and regional-manager accounts receive a permanent code such as
`NV000001` from PostgreSQL when provisioned. Migration `0012_employee_identifiers`
also assigns codes to existing account assignments. The database identity and
unique constraints prevent duplicates during concurrent creation. Codes stay
the same after renaming, transfers, role changes or locking; deleting an account
retains its identifier, so another account never reuses it. Failed provisioning
may leave gaps in the sequence. The code is shown in employee management and
the personal profile; login continues to use the assigned username.

Token verification tolerates at most five seconds of clock drift using Firebase
Admin's [`clock_skew_seconds`](https://firebase.google.com/docs/reference/admin/python/firebase_admin.auth#verify_id_token).
This avoids rejecting newly issued tokens when a local Windows clock is slightly
behind Firebase. Signature, project, revocation and current-account checks remain
enabled. Server clocks should still use automatic time synchronization.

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
New stores require latitude and longitude plus an attendance radius (default
100 metres; configurable from 1 to 1,000 metres). Store these coordinates from
the actual store location on a map. Existing stores keep their data and show
"Chưa cấu hình GPS chấm công" until an admin edits the store to add coordinates.
An employee only selects a store: GPS is resolved from that current store,
without copying it into the employee record or Firebase token. Store edits and
employee transfers therefore take effect on the next profile/directory fetch.
`GET /api/me` returns `attendanceLocation` with `storeId`, `latitude`, `longitude`
and `radiusMeters`, or null for an unconfigured store/non-employee account.
These are attendance location settings; shift/GPS/face verification is a
separate attendance workflow.

The store form also supports **Chọn trên bản đồ** on Android and Web. Pan/zoom,
tap to place a pin, or submit an address search, then confirm the position.
The attendance radius is drawn in metres. Confirming only fills the form;
the store is persisted when **Lưu** is pressed. Back cancels the map selection.
Tiles come from OpenStreetMap with visible linked attribution, an identified
native client and flutter_map's default HTTP-aware caching; only visible tiles
are requested, without offline downloads. The tile URL can be replaced using
`--dart-define=HRM_MAP_TILE_URL=https://your-provider/{z}/{x}/{y}.png`.
Follow the [OSM tile usage policy](https://operations.osmfoundation.org/policies/tiles/)
and update attribution if changing to a different data source.

Address search uses authenticated `POST /api/admin/map/search` with
`{"query":"address or place"}`. Only explicit searches are forwarded, with a
24-hour, 128-entry memory cache and at most one outbound lookup per second per
backend process. The default [Photon public demo](https://github.com/komoot/photon#demo-server)
is intended for very occasional searches during store setup, without an
availability guarantee. Set `HRM_MAP_SEARCH_URL` to your own Photon-compatible
endpoint for frequent use or a multi-worker deployment. Internet is required;
search failures preserve the pin and manual selection remains available.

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

## Product sales and confirmed revenue

Open **KPI bán hàng** in a real session. Directors use **Danh mục sản phẩm** to
create unique SKU codes, names and whole-VND prices, update prices, or mark
products as no longer sold. Codes are immutable. Product versions protect
against overwriting another director's changes. Staff see active products.

Employees open **Đơn bán hàng → Lập đơn bán**, select products and quantities,
and optionally record an external invoice number. The server takes the employee,
store and region from the authenticated organization assignment and calculates
all line amounts and totals from locked catalog prices. Submitted unit prices,
employee IDs or totals are rejected. An order saves product name/code, version
and unit-price snapshots; later catalog changes do not reprice existing orders.
The price is the catalog price when the order is recorded, including when the
sale date is entered for an earlier month. No discount/tax rules are
applied separately. Amounts are whole VND.

Each form has a stable idempotency key. A supplied external invoice number must
be unique among active orders at that store. Before an order is confirmed, an
employee can cancel their own order with a reason; managers can cancel orders
at stores they manage and directors can cancel company orders. Cancelled
orders and their history remain available and no longer count toward revenue.
A corrected invoice can be entered again after its original order is cancelled.

The KPI screen and home card display recorded revenue divided by the user's
monthly target, including percentages above 100%. Employees see personal
sales; managers see their KPI region's sales; directors see company sales from
the underlying orders. Company revenue is not calculated by summing managers'
totals, which avoids double counting when managers share a region. KPI
recipients also show their sales. Revenue not yet confirmed is provisional.
Order store/region labels are snapshots, so later transfers do not reattribute
previous sales. Management access to store details and confirmation uses the
store's current region assignment.

Managers use **Doanh thu điểm bán** to confirm revenue at any time, including
the current month. Open an order and select **Chốt đơn bán**, or select
**Chốt tất cả** on an employee's card to confirm that employee's
currently pending orders at the store in the selected month. A revision check
prevents a bulk confirmation from using a stale total after a concurrent change.
Only confirmed orders are locked against cancellation. Further orders can still
be entered for the same employee/store/month and confirmed later. Totals show
recorded, confirmed and pending revenue; confirmed orders are never counted twice.
Only the manager currently responsible for the store can confirm. Directors can
revoke a single order's confirmation with a reason, or revoke all confirmations
at a store for the month. Immutable confirmation batches, included order IDs,
employee totals and audit records remain available after revocation.

**Doanh thu đã chốt** shows the current confirmed revenue inputs by employee
and store. Employees read only their own inputs; managers read stores in their
region; directors read all inputs. Payroll uses the source `confirmation_ids` and
`order_ids`: revoking one order removes only that order from the current eligible
revenue, while already finalized salary statements retain their original sources.

API routes: `GET/POST /api/products`, `PATCH /api/products/{id}`,
`GET/POST /api/sales/orders`, `GET /api/sales/orders/{id}`,
`POST /api/sales/orders/{id}/cancel`, `POST /api/sales/orders/{id}/confirm`,
`POST /api/sales/orders/{id}/reopen`, `GET /api/sales/summary?month=YYYY-MM`,
`GET /api/sales/stores/{id}?month=YYYY-MM`,
`POST /api/sales/stores/{id}/employees/{uid}/confirm`,
`POST /api/sales/stores/{id}/reopen`, and
`GET /api/sales/payroll-input?month=YYYY-MM`. Product changes, orders,
cancellations and confirmations are audited. Migration `0006_sales_revenue`
adds the catalog, ledger and revenue snapshots to PostgreSQL. Migration
`0007_order_confirmations` changes confirmation to individual orders, preserving
previously valid monthly confirmations and their zero-sales acknowledgements.
Apply it with the old API stopped. The legacy store `/confirm` API confirms only
currently pending orders and no longer locks the month. Downgrade is blocked
after using partial confirmations because the old model cannot represent them.

## Monthly salary policies and statements

Real accounts open **Bảng lương** (or **Chốt lương** for supervisors). The formula
for sales employees is **tenure-based base salary + confirmed monthly revenue ×
store commission rate − personal monthly penalty**. It does not yet include tax,
insurance, attendance proration, or other statutory/contractual additions.
Manager salary has its own policy described below. Director personal salary is
not inferred from sales-staff or manager rules.

Directors open **Bảng lương → Cấu hình lương nhân viên**, choose the month, then configure:

- **Chính sách:** salary tiers beginning at 0 months, distinct minimum tenure
  thresholds, whole-VND base salary, and A/B/C commission percentages. Rates have
  up to two decimal places in percent and are stored as integer basis points.
- **Cấp điểm bán:** classify stores A/B/C for that month's policy. An employee
  with sales at several stores receives separate commissions using the relevant
  grade of each store. Commission is rounded half up to VND per store, then summed.
- **Nhân viên:** record each employee's actual start date and personal monthly
  penalty/reason. Penalties default to 0 VND. A positive amount requires a reason
  of at least five characters. Complete calendar
  months are evaluated at the last day of the salary month; the highest attained
  threshold determines base salary. Missing tenure, policy or grade is shown as a
  blocking configuration issue instead of inventing salary defaults.

Policies are immutable versions for an explicit month. A previous month's policy
can be copied, but must be saved to apply. Changing a policy or start date
recalculates drafts and never rewrites finalized salary statements.

Training attendance and course completion continue to be tracked independently.
New salary calculations do not automatically deduct money for training absence.
Directors enter a separate monthly amount and reason for each employee. Copying
an employee policy into a new month copies tiers, rates and store grades and
starts personal penalties at zero. Archived salary statements created under the
old training-deduction formula retain their original calculation and explanation.

Employees see only their own salary; managers see their own manager salary and
their currently assigned region's sales staff; directors see staff, managers and
archived finalized statements. Managers cannot read other managers' salaries.
Managers or directors inspect salary details and finalize each employee after
month end, once pending sales have been confirmed or cancelled. A preview hash
prevents a stale close after sales, tenure, rates or personal penalties change. Transaction
locks serialize concurrent closes and source changes. Finalized snapshots retain
the policy/version, tier, store breakdown, source orders/confirmations, personal
penalty/reason and calculation. Only directors reopen with a reason; previous versions
remain archived. This operation calculates and records salaries, not bank payments.

Migration `0008_payroll` adds salary policies, tenure profiles, statements, audit
events and optional training end times. It creates no sample salaries and does
not infer employment dates or store grades from account creation.

API: `GET /api/payroll?month=YYYY-MM`, `GET/POST /api/payroll/settings`,
`PATCH /api/payroll/profiles/{uid}`,
`GET /api/payroll/employees/{uid}?month=YYYY-MM`,
`POST /api/payroll/employees/{uid}/close`,
`POST /api/payroll/employees/{uid}/reopen`, and
`POST /api/training/{id}/finish`.

### Regional manager salary

Directors open **Bảng lương → Cấu hình lương quản lý** and choose a month. This
policy has independent tenure salary tiers for managers and one common commission
percentage applying to every manager. Each manager has a separate monthly penalty
amount and penalty reason, defaulting to zero when none is entered.
A positive penalty requires a reason of at least five characters. Start dates
are recorded on the manager's card using the same versioned tenure profiles.
No salary amount or manager commission rate is guessed when configuration is missing.

The formula is **manager tenure salary + total confirmed regional revenue ×
manager commission rate − manually configured monthly penalty**. The revenue
comes from all active, confirmed orders at all stores currently assigned to the
manager's region(s), counted once per order. Store A/B/C grades are for sales
staff, not manager commissions. Manager commission is rounded half up to VND
once after adding the stores' revenue. Training deductions are not automatically
applied to managers. Penalties must be entered by a director for each month.
Copying a prior month's manager policy copies tiers and percentages and resets
penalties/reasons to zero/empty for the new month.

Managers read their own salary and its region/store breakdown; only directors
configure, finalize or reopen manager salary. Staff payroll permissions are
unchanged. A manager's scope is resolved from current assignment when calculating
a draft, and the finalized snapshot preserves that scope, source orders,
commission rate and penalty reason. Month-end, pending-sale and stale-preview
checks also apply to managers. Region membership and source sales are locked
during finalization; a concurrent store-membership change requires a reload.

Migration `0009_manager_payroll` adds `manager_payroll_policies` without rewriting
employee policies or finalized statements. It creates no sample manager policies
or salaries. Downgrade is blocked once manager financial settings exist. Manager
setup uses `GET/POST /api/payroll/manager-settings`; shared tenure and statement
endpoints accept manager UIDs with the director-only write restrictions above.

Current policy settings are stored as immutable JSON schema version 2 in the
existing PostgreSQL policy tables. Employee settings contain an `employees` map
of UID to `{penalty, penalty_reason}`. Manager settings contain one top-level
`rate_bps` and a `managers` map of personal penalties/reasons. Per-manager rate
overrides and the old automatic `training_penalty` input are rejected.

Legacy policy records are preserved. Setup reads provide a reviewable version
with `requires_review=true`; directors must save the month to append the new
format before finalizing additional salaries. If all old manager rates agree,
that rate is suggested; if they differ, the common-rate field is left blank for
the director to choose. No conflicting financial rate is selected automatically.
Employee automatic training fees are not copied into personal penalties.
Finalized snapshots are never recalculated by this transition. No database schema
migration or automatic creation of replacement financial policies is needed.

Before using training deductions for actual wage payments in Vietnam, review the
applicable employment rules: Article 127(2) prohibits monetary fines or wage cuts
as disciplinary measures, including cuts to revenue-based wage components.
See [the Ministry of Home Affairs explanation](https://baochinhphu.vn/cong-ty-co-duoc-phep-xu-phat-bang-hinh-thuc-tru-luong-doanh-thu-102261130100437976.htm).
