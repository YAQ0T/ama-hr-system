# AMA HR System

Local-network attendance app with three roles (admin, manager, worker), username/password login, admin-approved device sessions, punch corrections (admin only approves), date-filtered punch editing, per-user target hours, and CSV export with totals. Backed by Postgres + Express.

## Stack & Ports
- Flutter app (mobile/web). For web dev, use port `6173` (avoid 5173/5174): `flutter run -d chrome --web-port 6173`.
- Node/Express API in `Server/` on port `6001`.
- Postgres database (configure via `Server/.env`).

## Backend (Express + Postgres)
1) Install deps (already vendored): `cd Server && npm install` if needed.
2) Configure env: copy `Server/.env.example` to `Server/.env` and set `DATABASE_URL`, `JWT_SECRET`, `PORT=6001`.
3) Apply schema + seed sample data:
   ```bash
   cd Server
   node seed.js
   ```
4) Run API:
   ```bash
   cd Server
   node server.js
   # or npm run dev
   ```
   Health check: `curl http://localhost:6001/health`

Key endpoints (all under `/api`):
- `POST /auth/login` with `{ username, password, deviceId }` -> pending approval or session + JWT.
- `GET /punches` (date range), `POST /punches` (auto-toggle), `PATCH /punches/:id` (admin/manager edit time/type).
- `GET/POST /corrections`, `POST /corrections/:id/act` (admin only).
- `GET/POST /users`, `DELETE /users/:id`, `POST /users/:id/password`, `GET/POST /holidays`.
- `GET /export` with `userId`, `start`, `end` -> CSV + totalHours/targetHours (admin any user; worker only self).
- Public roster (optional): `GET /public/users`.
- Login approvals: `POST /auth/login` requires `{username, password, deviceId}`. If no active session exists, the request becomes pending until an admin approves via `GET /login-requests` and `POST /login-requests/:id/act`. Only one active session per user; logging out requires admin approval before the user can log in again.

## Frontend (Flutter)
- API base URL defaults to `http://10.10.10.110:6001`; override with Dart define `--dart-define=API_BASE_URL=http://<host>:6001`.
- Each device should set a stable device ID: `--dart-define=DEVICE_ID=kiosk-01` (used to enforce single-device sessions and admin approval).
- Login: username + password (no kiosk grid).
- Workers: big Clock In/Out, correction request, self export (date range).
- Managers: day filter, edit worker punches for chosen day, view corrections (admin approves), reports.
- Admins: full control (add/delete users, change passwords, set target hours, edit punches per day, manage holidays, approve logins, export any user range with totals).

## Build for devices (LAN)
Use your machine's LAN IP (reachable from phones/PCs) in `API_BASE_URL`. Examples:
- Android (debug): `flutter run -d <device> --dart-define=API_BASE_URL=http://10.10.10.110:6001 --dart-define=DEVICE_ID=android-01`
- Android (release APK): `flutter build apk --release --dart-define=API_BASE_URL=http://10.10.10.110:6001 --dart-define=DEVICE_ID=android-01`
- iOS (sim/device): `flutter run -d <device> --dart-define=API_BASE_URL=http://10.10.10.110:6001 --dart-define=DEVICE_ID=iphone-01` (for App Store/TestFlight, build/sign via Xcode after `flutter build ios --release ...`)
- Windows desktop: `flutter build windows --dart-define=API_BASE_URL=http://10.10.10.110:6001 --dart-define=DEVICE_ID=windows-01`

Tips:
- Android emulator can use `http://10.0.2.2:6001`; iOS simulator can use `http://127.0.0.1:6001` if the API runs on the same Mac; physical devices need the LAN IP.
- The API server binds to `0.0.0.0` by default; ensure your firewall allows port 6001.
- Keep `DEVICE_ID` stable per device to avoid re-approval churn.

## Notes
- Postgres schema lives in `Server/schema.sql`; audit log table is available for future UI wiring.
- Ports: backend 6001; frontend web dev 6173 (override via `flutter run -d chrome --web-port 6173`).
