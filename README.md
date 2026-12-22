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
     "CHATBOT_URL": "http://127.0.0.1:8000",
     "CLOUDINARY_CLOUD_NAME": "your-cloud-name",
     "CLOUDINARY_UPLOAD_PRESET": "your-unsigned-preset"
   }
   ```
   *(Omit `CHATBOT_URL` if you want mock bot logs/FAQs while testing Supabase login.)*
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

