# AMA HR System

Attendance system with three roles: admin, manager, worker. The client is a Flutter app (mobile, web, desktop) backed by a Node/Express + Postgres API, and can be used on a local network or exposed on a public network.

## What it does
- Workers clock in/out, request corrections, and export their own date ranges.
- Managers review and edit worker punches by day, and review corrections (admin approves).
- Admins manage users, target hours, holidays, punch edits, corrections, and device login approvals.

## How it works
- API: `Server/` (Node/Express + Postgres), default port `7001`, binds to `0.0.0.0` for LAN or public hosting.
- Auth: username/password + device ID. First-time logins require admin approval.
- Sessions: only one active session per user; logout requires admin approval before re-login.
- Health check: `curl http://localhost:7001/health`.

Key endpoints (all under `/api`):
- `POST /auth/login` with `{ username, password, deviceId }`.
- `GET /punches`, `POST /punches`, `PATCH /punches/:id`.
- `GET/POST /corrections`, `POST /corrections/:id/act` (admin only).
- `GET/POST /users`, `DELETE /users/:id`, `POST /users/:id/password`.
- `GET/POST /holidays`.
- `GET /export` with `userId`, `start`, `end` for CSV + totals.
- Optional public roster: `GET /public/users`.
- Login approvals: `GET /login-requests`, `POST /login-requests/:id/act`.

## Install and run

### Prerequisites
- Flutter SDK
- Node.js + npm
- Postgres

### Backend (API + database)
1) `cd Server`
2) Install deps if needed:
   ```bash
   npm install
   ```
3) Create `Server/.env`:
   - `DATABASE_URL=...`
   - `JWT_SECRET=...`
   - `PORT=7001`
4) Apply schema + seed sample data:
   ```bash
   node seed.js
   ```
5) Run the API:
   ```bash
   node server.js
   # or npm run dev
   ```

### Frontend (Flutter client)
1) From repo root:
   ```bash
   flutter pub get
   ```
2) Run on a device:
   ```bash
   flutter run -d <device> \
     --dart-define=API_BASE_URL=http://<host>:7001 \
     --dart-define=DEVICE_ID=<stable-id>
   ```
3) Run web (dev):
   ```bash
   flutter run -d chrome --web-port 7173 \
     --dart-define=API_BASE_URL=http://<host>:7001 \
     --dart-define=DEVICE_ID=<stable-id>
   ```

## Using the app
1) Start the API server.
2) Run the Flutter client with `API_BASE_URL` pointing to the API host.
3) Log in with a user account. First-time device logins show up under admin login approvals.
4) Use the role-specific screens to punch, request corrections, review/approve, and export data.

## Build for devices (LAN or public network)
Use your machine's LAN IP in `API_BASE_URL` so phones/PCs can reach the server, or use a public URL when hosting on the internet.

Examples:
- Android (debug): `flutter run -d <device> --dart-define=API_BASE_URL=http://10.10.10.110:7001 --dart-define=DEVICE_ID=android-01`
- Android (release APK): `flutter build apk --release --dart-define=API_BASE_URL=http://10.10.10.110:7001 --dart-define=DEVICE_ID=android-01`
- iOS (sim/device): `flutter run -d <device> --dart-define=API_BASE_URL=http://10.10.10.110:7001 --dart-define=DEVICE_ID=iphone-01`
- Windows desktop: `flutter build windows --dart-define=API_BASE_URL=http://10.10.10.110:7001 --dart-define=DEVICE_ID=windows-01`

Tips:
- Android emulator can use `http://10.0.2.2:7001`; iOS simulator can use `http://127.0.0.1:7001`.
- The API server binds to `0.0.0.0`; ensure your firewall allows port 7001.
- Keep `DEVICE_ID` stable per device to avoid re-approval churn.
 - For public hosting, prefer `https://` with a reverse proxy (80/443) and restrict access as needed.

## Secrets and sensitive files
This repo ignores secrets by default. Do not commit:
- `.env` and `.env.*` files.
- Private keys and keystores (`*.pem`, `*.key`, `*.p12`, `*.pfx`, `*.jks`, `*.keystore`, `*.mobileprovision`).
- If a secret was committed previously, remove it from git history and rotate it.

## Notes
- Postgres schema lives in `Server/schema.sql`.
- Frontend web dev port is `7173` (avoid 5173/5174).
- Default API base URL in the app is `http://10.10.10.110:7001`; override with `--dart-define=API_BASE_URL=...`.
