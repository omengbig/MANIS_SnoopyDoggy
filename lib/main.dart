import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app.dart';
import 'services/offline.dart';
import 'providers/data_providers.dart';
import 'services/shelf_api_client.dart';
import 'repositories/supabase_repositories.dart';
import 'repositories/supabase_auth_repository.dart';
import 'services/chatbot_client.dart';
import 'services/cloudinary.dart';

// Set via `flutter run --dart-define-from-file=env.json` (gitignored).
// Without them the app runs on the mock repositories.
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const _apiUrl = String.fromEnvironment('API_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Cached lists and queued stock edits survive restarts (NFR-SUS-03).
  final prefs = await SharedPreferences.getInstance();
  const useSupabase = _supabaseUrl != '' && _supabaseKey != '';
  if (useSupabase) {
    await Supabase.initialize(url: _supabaseUrl, publishableKey: _supabaseKey);
  }
  runApp(
    ProviderScope(
      retry: loadRetry,
      overrides: [
        localStoreProvider.overrideWithValue(LocalStore(prefs)),
        if (useSupabase) ...[
          usingMockDataProvider.overrideWithValue(false),
          authRepositoryProvider.overrideWithValue(
            SupabaseAuthRepository(Supabase.instance.client.auth),
          ),
          appointmentRepositoryProvider.overrideWithValue(
            SupabaseAppointmentRepository(Supabase.instance.client),
          ),
          customerRepositoryProvider.overrideWithValue(
            SupabaseCustomerRepository(Supabase.instance.client),
          ),
          inventoryRepositoryProvider.overrideWithValue(
            SupabaseInventoryRepository(Supabase.instance.client),
          ),
          salesRepositoryProvider.overrideWithValue(
            SupabaseSalesRepository(Supabase.instance.client),
          ),
          customerMessageRepositoryProvider.overrideWithValue(
            SupabaseCustomerMessageRepository(Supabase.instance.client),
          ),
          designRepositoryProvider.overrideWithValue(
            SupabaseDesignRepository(Supabase.instance.client),
          ),
          photoUploaderProvider.overrideWithValue(CloudinaryUploader()),
          appointmentsRealtimeProvider.overrideWith(
            (ref) => ref.watch(
              supabaseAppointmentsRealtimeProvider(Supabase.instance.client),
            ),
          ),
          botAdminRepositoryProvider.overrideWithValue(
            SupabaseBotAdminRepository(Supabase.instance.client),
          ),
        ],
        // Supabase first: it is the owner app's source of truth and supports
        // edits. The Shelf server is read-only for services, and when it isn't
        // running every screen that joins bookings to services would fail.
        if (useSupabase)
          serviceRepositoryProvider.overrideWithValue(
            SupabaseServiceRepository(Supabase.instance.client),
          )
        else if (_apiUrl != '')
          serviceRepositoryProvider.overrideWithValue(
            ShelfServiceRepository(ShelfApiClient(baseUrl: _apiUrl)),
          ),
      ],
      child: const ManisApp(),
    ),
  );
}
