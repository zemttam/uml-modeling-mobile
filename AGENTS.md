# mobile AGENTS.md

# What this is
- The Android companion app for the UML 2 Class-Diagram modeling platform (a Dart/Flutter project, `com.umlmodeller.mobile`), living alongside `backend/` and `frontend/`.
- It is a read-only companion: Log In / Sign Up, a Dashboard listing the user's projects, and a live, view-only project screen fed by the backend's Socket.IO `/diagrams` namespace. It emits no edits and creates/import/deletes nothing.
- Backend contracts are consumed as-is from `backend/` (REST `/auth/*`, `/projects`, `/projects/:id`; Socket.IO namespace `/diagrams`). Deep link hosts map to backend environments (production / LAN / emulator localhost).

# Commands
- Run (device/emulator): `flutter run`
- Analyze: `flutter analyze`
- Tests: `flutter test`
- Dependencies: `flutter pub get`

# Toolchain
- Package manager is pub (`pubspec.yaml` / `pubspec.lock`) — never hand-edit `pubspec.lock`.
- Dart dependencies are pinned to major versions in `pubspec.yaml`; when bumping, keep `socket_io_client`'s major matching the backend's `socket.io` server major (see `backend/package.json`, currently socket.io 4 / Engine.IO protocol v4 → `socket_io_client` ^3).
- Android is the only shipping target; there is no iOS/web target folder. The `linux/` folder is a desktop test harness only — used to build, run, and exercise the app (and its suite) in environments without an Android device. Android intent filters, app links, and the emulator hosts (10.0.2.2) remain Android-specific. Trust code over docs.
