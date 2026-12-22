# MANIS — Manicure Appointment Management & Inventory System

**MANIS** is a nail salon management system built for **by.cashlyn** by **Team Snoopy Doggy (G01_T02)** for *TMA3084 Software Engineering Laboratory*.

It consists of two main parts:
- **Owner App (`lib/`)** — Flutter mobile/tablet app for managing the daily schedule, booking requests & deposits, services, stock levels, and AI chatbot logs/FAQs.
- **Backend Server (`server/`)** — Dart Shelf REST API that connects the owner app, WhatsApp booking assistant, Supabase (PostgreSQL + Auth), and Google Gemini API.

## Tech Stack

- **Frontend:** Flutter & Dart (`^3.13.5`), Riverpod, GoRouter, Material 3
- **Backend:** Dart `shelf` & `shelf_router`
- **Database & Auth:** Supabase (PostgreSQL & Auth)
- **AI:** Google Gemini API
- **Dev Environment:** Docker Compose & ngrok

---

## Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel, Dart `^3.13.5`)
- [Docker Desktop](https://www.docker.com/products/docker-desktop/) *(optional — needed for Docker + ngrok)*

---

## 1. Run the Flutter App

### Option A: Mock Mode (Quickest — no API keys needed)
Without `env.json`, the app runs automatically with built-in sample data:

```bash
flutter pub get
flutter run
```

- **Demo login:** `admin@gmail.com` / `admin`

### Option B: Connected Mode (Supabase & Backend API)
1. Copy `env.example.json` to `env.json` (gitignored) and fill in your keys:
   ```json
   {
     "SUPABASE_URL": "https://your-project.supabase.co",
     "SUPABASE_PUBLISHABLE_KEY": "your-publishable-key",
     "API_URL": "",
     "CHATBOT_URL": "",
     "CLOUDINARY_CLOUD_NAME": "your-cloud-name",
     "CLOUDINARY_UPLOAD_PRESET": "your-unsigned-preset"
   }
   ```
   *(`API_URL` and `CHATBOT_URL` are optional and unused once Supabase is set: services, bot logs and FAQs
   then come from Supabase.)*
   *(The Cloudinary keys let the owner attach a nail result photo at Mark Completed. Create an **unsigned**
   upload preset in Cloudinary → Settings → Upload. Without them, completing works but the photo button
   explains that photo upload isn't set up. Photos are saved in `designs`, linked by `sale_id`.)*
2. Run `supabase/migrations/20261217120000_manis_rules.sql` once in the Supabase SQL editor. It adds the
   service, booking-source and no-overlap rules (BR-03) and the reschedule request columns. If existing
   rows break a rule, it lists them and changes nothing.
3. Run the app with `--dart-define-from-file`:
   ```bash
   flutter run --dart-define-from-file=env.json
   ```

---

## 2. Run the Backend Server

### Option A: Run directly with Dart
```bash
cd server
dart pub get
dart run bin/server.dart
```
- Server runs at `http://localhost:8080` (health check: `GET /health`).

### Option B: Run with Docker Compose + ngrok
1. Copy `.env.example` to `.env` (gitignored) and fill in your Supabase, Gemini, and ngrok keys.
2. Start the containers:
   ```bash
   docker compose up --build
   ```
   *(To run only the API server without ngrok: `docker compose up --build server`)*
- **API Server:** `http://localhost:8080`
- **ngrok Inspector (public HTTPS URL):** `http://localhost:4040`

---

## 3. Quality Checks, Tests & Build

```bash
# Format all Dart code
dart format .

# Flutter app checks & tests
flutter analyze
flutter test

# Backend server checks & tests
cd server
dart analyze
dart test

# Build release Android APK
flutter build apk --release --dart-define-from-file=env.json
```

---

## 4. iOS Build via Codemagic & Sideloading on Windows

Puts the connected app on a real iPhone or iPad without a Mac or a paid Apple account. Codemagic builds an
**unsigned** `MANIS.ipa`, and Sideloadly signs it with your free Apple ID and installs it over USB.

1. **Set up Codemagic (once).**
   - Sign up at [codemagic.io](https://codemagic.io) with a **personal** account: it gets 250 free M2 build
     minutes a month, while teams get none.
   - Add this repository and choose the `codemagic.yaml` configuration.
   - In the app's **Environment variables** tab, add the six keys from Option B above to a group named
     `manis_app_env`, and tick **Secret** for each. `API_URL`, `CHATBOT_URL` and the Cloudinary keys are
     optional and may be left out (without the Cloudinary keys, photo upload is off).
   - Paste bare values without quotes. URLs must start with `https://`. Never use a Supabase `sb_secret_` or
     `service_role` key, because anyone with the `.ipa` can read what is inside it.
2. **Build.** Click **Start new build**, pick a branch that contains `codemagic.yaml`, pick
   **MANIS iOS (unsigned, for Sideloadly)**, then download `MANIS.ipa` when it finishes. Pushing a `v*` tag
   also starts a build, but only once the repository has a Codemagic webhook.
3. **Set up Windows (once).** Install iTunes and iCloud from Apple's website, not the Microsoft Store
   (uninstall any Store versions first). Then install Sideloadly from <https://sideloadly.io>.
4. **Install.** Connect the device by USB and tap **Trust** on it. Drag `MANIS.ipa` into Sideloadly, enter
   your own Apple ID, and press **Start**.
5. **Allow it on the device.**
   - Settings → General → VPN & Device Management: trust your Apple ID's profile.
   - iOS 16 or later: turn on Settings → Privacy & Security → Developer Mode, then restart. The option may
     appear only after the first install.
6. **Refresh every 7 days.** After that the app stops opening. Install it again with the **same** Apple ID,
   or let Sideloadly refresh it over Wi-Fi or USB. A free Apple ID allows 3 sideloaded apps per device.

| Problem | Cause and fix |
| --- | --- |
| The demo login works | The app is in Mock Mode because the Supabase keys are missing. Check the group, then rebuild. |
| The build stops with `SUPABASE_URL is empty` | The `manis_app_env` group is missing or misnamed. |
| Sideloadly does not detect the device | The Microsoft Store iTunes is installed. Replace it with Apple's version. |
| "Maximum number of installed apps" | Remove another sideloaded app from the device. |

---

## Project Structure

```text
├── lib/                 # Flutter owner app, laid out per SDS 3.1:
│   ├── core/            #   app, router, theme, formatters
│   ├── models/          #   data classes (Appointment, Customer, Sale, ...)
│   ├── repositories/    #   repository interfaces, Supabase and mock versions
│   ├── services/        #   offline cache, connectivity, chatbot and Shelf API clients
│   ├── providers/       #   Riverpod providers and auth state
│   ├── screens/         #   one folder per screen (UI-01 to UI-10)
│   └── widgets/         #   shared widgets and the adaptive shell
├── test/                # Flutter unit & widget tests
├── server/              # Dart Shelf backend API, Dockerfile, and server tests
├── ngrok/               # ngrok HTTPS tunnel config for local development
├── docs/                # Project Proposal, signed SRS, and AI usage log (LOGAI.md)
└── .github/workflows/   # GitHub Actions CI pipeline
```

> **Security Note:** Never commit `.env` or `env.json` to Git. Keep all Supabase, Gemini, and ngrok keys local.

