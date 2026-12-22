import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/appointment.dart';
import '../models/customer.dart';
import '../models/enums.dart';
import '../models/inventory_item.dart';
import '../models/sale.dart';
import '../models/service.dart';
import '../core/utils/formatters.dart';
import '../repositories/mock/mock_repositories.dart';
import '../services/cloudinary.dart';
import '../services/offline.dart';
import '../repositories/repositories.dart';

/// Three quick retries hide a network blip. Riverpod's default of ten keeps
/// the spinner up for about 40 s before the error card can show. A load that
/// already used up [loadLimit] is not tried again (D08).
Duration? loadRetry(int retryCount, Object error) =>
    error is TimeoutException && error.duration == loadLimit
    ? null
    : ProviderContainer.defaultRetry(retryCount, error, maxRetries: 3);

/// True unless main.dart connected Supabase. In mock mode nothing is saved
/// beyond this app session, so the login screen says so.
final usingMockDataProvider = Provider<bool>((ref) => true);

// shortcut: mock repositories with seeded by.cashlyn data; override with API
// repositories once backend #7 is ready.
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => MockAuthRepository(),
);
final appointmentRepositoryProvider = Provider<AppointmentRepository>(
  (ref) => MockAppointmentRepository(),
);
final customerRepositoryProvider = Provider<CustomerRepository>(
  (ref) => MockCustomerRepository(),
);
final serviceRepositoryProvider = Provider<ServiceRepository>(
  (ref) => MockServiceRepository(ref.watch(appointmentRepositoryProvider)),
);
final inventoryRepositoryProvider = Provider<InventoryRepository>(
  (ref) => MockInventoryRepository(),
);
final salesRepositoryProvider = Provider<SalesRepository>(
  (ref) => MockSalesRepository(null, ref.watch(appointmentRepositoryProvider)),
);
final customerMessageRepositoryProvider = Provider<CustomerMessageRepository>(
  (ref) => MockCustomerMessageRepository(),
);
final designRepositoryProvider = Provider<DesignRepository>(
  (ref) => MockDesignRepository(),
);

/// An appointment joined with its customer and service, for UI-02 and UI-03.
class Booking {
  const Booking(this.appointment, this.customer, this.service);
  final Appointment appointment;
  final Customer customer;
  final Service service;

  Map<String, Object?> toJson() => {
    'appointment': appointment.toJson(),
    'customer': customer.toJson(),
    'service': service.toJson(),
  };

  factory Booking.fromJson(Map<String, dynamic> j) => Booking(
    Appointment.fromJson(j['appointment'] as Map<String, dynamic>),
    Customer.fromJson(j['customer'] as Map<String, dynamic>),
    Service.fromJson(j['service'] as Map<String, dynamic>),
  );
}

/// One MYT day's bookings in startAt order (UI-02). Key: `mytDayOf(...)`.
final dayBookingsProvider = FutureProvider.family<List<Booking>, DateTime>(
  (ref, mytDay) => _bookings(
    ref,
    'bookings:day:${mytDay.toIso8601String()}',
    ref.watch(appointmentRepositoryProvider).forDay(mytDay),
  ),
);

/// One Mon–Sun MYT week's bookings in startAt order (UI-02_A List view).
/// Key: `mondayOfWeek(mytDay)`. Only watched when the owner switches to List.
final weekBookingsProvider = FutureProvider.family<List<Booking>, DateTime>((
  ref,
  mondayMyt,
) {
  final repo = ref.watch(appointmentRepositoryProvider);
  final days = [
    for (var i = 0; i < 7; i++) repo.forDay(mondayMyt.add(Duration(days: i))),
  ].wait;
  // Not awaited here: a failed day must reach the saved copy in [_bookings].
  return _bookings(
    ref,
    'bookings:week:${mondayMyt.toIso8601String()}',
    days.then((days) => [for (final d in days) ...d]),
  );
});

/// Booking and cancellation requests in startAt order (UI-03, tab badge).
final pendingBookingsProvider = FutureProvider<List<Booking>>(
  (ref) => _bookings(
    ref,
    'bookings:pending',
    ref.watch(appointmentRepositoryProvider).pending(),
  ),
);

/// One appointment with its customer and service (UI-04).
final bookingProvider = FutureProvider.family<Booking, String>((
  ref,
  appointmentId,
) async {
  final list = await _bookings(
    ref,
    'bookings:id:$appointmentId',
    ref
        .watch(appointmentRepositoryProvider)
        .byId(appointmentId)
        .then((a) => [a]),
  );
  return keepSavedMark(list, list.single);
});

/// After an appointment changes: refresh every list that shows it.
void invalidateBookings(WidgetRef ref, Appointment changed) {
  final day = mytDayOf(changed.startAt);
  ref
    ..invalidate(pendingBookingsProvider)
    ..invalidate(dayBookingsProvider(day))
    ..invalidate(weekBookingsProvider(mondayOfWeek(day)))
    ..invalidate(bookingProvider(changed.appointmentId));
  if (changed.customerId case final id?) {
    ref.invalidate(customerHistoryProvider(id));
  }
}

/// After a live change from elsewhere (bot, another device): refresh every
/// booking list. Only those on screen are fetched again straight away (D18).
void invalidateAllBookings(Ref ref) => ref
  ..invalidate(pendingBookingsProvider)
  ..invalidate(dayBookingsProvider)
  ..invalidate(weekBookingsProvider)
  ..invalidate(bookingProvider)
  ..invalidate(customerHistoryProvider);

/// The nail result photo taken at Mark Completed and what was used (FR-11).
/// Saved as a private `designs` row linked to the sale.
class NailPhoto {
  const NailPhoto({
    required this.bytes,
    required this.fileName,
    required this.gelPolishUsed,
    required this.colourCode,
    this.addOn,
  });

  final Uint8List bytes;
  final String fileName, gelPolishUsed, colourCode;
  final String? addOn;
}

/// The result of [completeBooking].
class CompletedVisit {
  const CompletedVisit(this.sale, {this.photoProblem});

  /// Carries [Sale.imageUrl] when the photo was saved.
  final Sale sale;

  /// Set when the booking and sale were saved but the photo wasn't.
  final String? photoProblem;
}

/// BR-12 Mark Completed: status to Completed (BR-07), a [Sale] for [amountRm]
/// (defaults to the service's price) paid by [method] (FR-12), the optional
/// [photo] saved as a design linked to the sale (FR-11), and the service's
/// stock deducted (FR-07). Visit history (FR-11) is the customer's completed
/// appointments, so it follows the status. Throws [StateError] when the
/// booking is no longer Confirmed.
///
/// The photo is uploaded first, so a failed upload changes nothing.
// shortcut: several requests, not one transaction; a failure after the
// status change leaves a completed visit without a sale. Move into one
// Supabase RPC if that happens in practice.
Future<CompletedVisit> completeBooking(
  WidgetRef ref,
  Booking b,
  PaymentMethod method, {
  double? amountRm,
  NailPhoto? photo,
}) async {
  final uploaded = photo == null
      ? null
      : await ref
            .read(photoUploaderProvider)
            .upload(photo.bytes, fileName: photo.fileName);
  final done = await ref
      .read(appointmentRepositoryProvider)
      .changeStatus(b.appointment.appointmentId, AppointmentStatus.completed);
  invalidateBookings(ref, done);
  final sale = await ref
      .read(salesRepositoryProvider)
      .record(
        Sale(
          saleId: '',
          appointmentId: done.appointmentId,
          serviceId: b.service.serviceId,
          amountRm: amountRm ?? b.service.priceRm,
          paymentMethod: method,
          paidAt: DateTime.now().toUtc(),
        ),
      );
  var saved = sale;
  String? photoProblem;
  if (photo != null && uploaded != null) {
    try {
      final design = await ref
          .read(designRepositoryProvider)
          .create(
            Design(
              designId: '',
              serviceId: b.service.serviceId,
              gelPolishUsed: photo.gelPolishUsed,
              colourCode: photo.colourCode,
              addOn: photo.addOn,
              imageUrl: uploaded.url,
              cloudinaryPublicId: uploaded.publicId,
              isPublic: false,
              saleId: sale.saleId,
            ),
          );
      saved = sale.withDesign(design);
    } catch (e) {
      debugPrint('Saving the nail photo failed: $e');
      photoProblem = "The visit and payment were saved, but the photo wasn't.";
    }
  }
  ref.invalidate(monthSalesProvider(mytMonthOf(sale.paidAt)));
  if (done.customerId case final cid?) {
    ref.invalidate(customerSalesProvider(cid));
  }
  await ref.read(inventoryRepositoryProvider).deductUsage(b.service.serviceId);
  ref.invalidate(inventoryProvider);
  return CompletedVisit(saved, photoProblem: photoProblem);
}

/// Joins appointments with their customers (fetched by id) and the cached
/// service list, keeping the result on the device under [cacheKey] for
/// offline reads. All watches happen before the first await.
Future<List<Booking>> _bookings(
  Ref ref,
  String cacheKey,
  Future<List<Appointment>> query,
) => cachedRead(
  ref,
  cacheKey,
  _join(
    ref.watch(customerRepositoryProvider),
    ref.watch(servicesProvider.future),
    query,
  ),
  (list) => encodeAll(list, (b) => b.toJson()),
  (json) => decodeAll(json, Booking.fromJson),
  isComplete: (list) => !list.any((b) => b.customer.profile.loadFailed),
);

Future<List<Booking>> _join(
  CustomerRepository customerRepo,
  Future<List<Service>> servicesFuture,
  Future<List<Appointment>> query,
) async {
  final appointments = await query;
  final (customers, services) = await (
    customerRepo.byIds({for (final a in appointments) ?a.customerId}),
    servicesFuture,
  ).wait;
  final c = {for (final x in customers) x.customerId: x};
  final s = {for (final x in services) x.serviceId: x};
  final sorted = [...appointments]
    ..sort((a, b) => a.startAt.compareTo(b.startAt));
  // A dangling id (record removed on the backend) degrades one card instead
  // of failing the whole schedule.
  return [
    for (final a in sorted)
      Booking(
        a,
        c[a.customerId] ??
            Customer(
              customerId: a.customerId ?? '',
              whatsappPhone: '',
              name: 'Unknown customer',
            ),
        s[a.serviceId] ??
            Service(
              serviceId: a.serviceId,
              name: 'Unknown service',
              serviceType: '',
              priceRm: 0,
              durationMax: a.endAt.difference(a.startAt).inMinutes,
              isActive: false,
            ),
      ),
  ];
}

/// Every customer by name (UI-06), kept on the device for offline reads.
final customersProvider = FutureProvider<List<Customer>>(
  (ref) => cachedRead(
    ref,
    'customers',
    ref.watch(customerRepositoryProvider).all(),
    (l) => encodeAll(l, (c) => c.toJson()),
    (j) => decodeAll(j, Customer.fromJson),
    isComplete: (l) => !l.any((c) => c.profile.loadFailed),
  ),
);

/// One customer by id (UI-06), fetched fresh so bot edits show up.
final customerProvider = FutureProvider.family<Customer?, String>((
  ref,
  customerId,
) async {
  final found = await ref
      .watch(customerRepositoryProvider)
      .byIds({customerId})
      .timeout(loadLimit);
  return found.firstOrNull;
});

/// One customer's appointments with their services, newest first (UI-06).
final customerHistoryProvider = FutureProvider.family<List<Booking>, String>((
  ref,
  customerId,
) async {
  final list = await _bookings(
    ref,
    'bookings:customer:$customerId',
    ref.watch(appointmentRepositoryProvider).forCustomer(customerId),
  );
  return keepSavedMark(list, list.reversed.toList());
});

/// After editing or deleting a customer: refresh the directory, detail, and
/// booking lists (which display customer names and allergy alerts).
void invalidateCustomer(WidgetRef ref, String customerId) => ref
  ..invalidate(customersProvider)
  ..invalidate(customerProvider(customerId))
  ..invalidate(customerHistoryProvider(customerId))
  ..invalidate(dayBookingsProvider)
  ..invalidate(weekBookingsProvider)
  ..invalidate(pendingBookingsProvider)
  ..invalidate(bookingProvider);

/// Retry for allergy information that failed to load (D11): every list and
/// page that shows it, so they can't disagree.
void reloadProfiles(WidgetRef ref) => ref
  ..invalidate(customersProvider)
  ..invalidate(customerProvider)
  ..invalidate(customerHistoryProvider)
  ..invalidate(dayBookingsProvider)
  ..invalidate(weekBookingsProvider)
  ..invalidate(pendingBookingsProvider)
  ..invalidate(bookingProvider);

/// Sales for one MYT month (UI-08). Key: `mytMonthOf(...)`.
final monthSalesProvider = FutureProvider.family<List<Sale>, DateTime>(
  (ref, month) => cachedRead(
    ref,
    'sales_${month.year}-${month.month}',
    ref.watch(salesRepositoryProvider).forMonth(month),
    (l) => encodeAll(l, (s) => s.toJson()),
    (j) => decodeAll(j, Sale.fromJson),
  ),
);

/// Completed sales with their nail photo and products for one customer
/// (UI-06B, UI-06D).
final customerSalesProvider = FutureProvider.family<List<Sale>, String>(
  (ref, customerId) => cachedRead(
    ref,
    'sales:customer:$customerId',
    _withDesigns(
      ref.watch(designRepositoryProvider),
      ref.watch(salesRepositoryProvider).forCustomer(customerId),
    ),
    (l) => encodeAll(l, (s) => s.toJson()),
    (j) => decodeAll(j, Sale.fromJson),
  ),
);

/// Adds each sale's photo and products from `designs`. A failure is passed on:
/// the gallery and receipt would otherwise look empty (D19).
Future<List<Sale>> _withDesigns(
  DesignRepository designs,
  Future<List<Sale>> query,
) async {
  final sales = await query;
  if (sales.isEmpty) return sales;
  final bySale = await designs.designsForSales([
    for (final s in sales) s.saleId,
  ]);
  return [
    for (final s in sales)
      switch (bySale[s.saleId]) {
        final d? => s.withDesign(d),
        null => s,
      },
  ];
}

/// Drops every cached list, e.g. on sign-in/out: rows hidden by RLS for one
/// session must not linger into the next.
void invalidateAllData(Ref ref) => ref
  ..invalidate(servicesProvider)
  ..invalidate(customersProvider)
  ..invalidate(customerProvider)
  ..invalidate(customerSalesProvider)
  ..invalidate(customerHistoryProvider)
  ..invalidate(dayBookingsProvider)
  ..invalidate(weekBookingsProvider)
  ..invalidate(pendingBookingsProvider)
  ..invalidate(bookingProvider)
  ..invalidate(inventoryProvider)
  ..invalidate(monthSalesProvider);

final servicesProvider = FutureProvider<List<Service>>(
  (ref) => cachedRead(
    ref,
    'services',
    ref.watch(serviceRepositoryProvider).all(),
    (l) => encodeAll(l, (s) => s.toJson()),
    (j) => decodeAll(j, Service.fromJson),
  ),
);

/// Inventory with stock edits still waiting to sync laid on top.
final inventoryProvider = FutureProvider<List<InventoryItem>>((ref) async {
  final pending = ref.watch(pendingStockProvider);
  final list = await cachedRead(
    ref,
    'inventory',
    ref.watch(inventoryRepositoryProvider).all(),
    (l) => encodeAll(l, (i) => i.toJson()),
    (j) => decodeAll(j, InventoryItem.fromJson),
  );
  return keepSavedMark(list, [for (final i in list) pending[i.itemId] ?? i]);
});

/// Stock edits made offline, newest per item, kept on the device and sent
/// when the connection returns (FR-07 offline, NFR-SUS-03, NFR-04).
// Only stock edits queue: status changes and sales need the server to settle
// races with the WhatsApp bot, so those stay online-only.
// shortcut: last write wins per item; add a server-side version check if two
// devices ever edit stock.
class PendingStock extends Notifier<Map<String, InventoryItem>> {
  static const _key = 'pending_stock';

  @override
  Map<String, InventoryItem> build() {
    ref.listen(onlineProvider, (was, now) {
      if (now && was == false) sync();
    });
    final saved = ref.read(localStoreProvider).read(_key);
    final items = saved == null
        ? const <InventoryItem>[]
        : decodeAll(jsonDecode(saved), InventoryItem.fromJson);
    // Edits queued before a restart go out as soon as the app is online.
    if (items.isNotEmpty && ref.read(onlineProvider)) Future.microtask(sync);
    return {for (final i in items) i.itemId: i};
  }

  void add(InventoryItem item) {
    state = {...state, item.itemId: item};
    _persist();
  }

  void remove(String itemId) {
    if (!state.containsKey(itemId)) return;
    state = {...state}..remove(itemId);
    _persist();
  }

  /// Sends queued edits in order. A network failure stops and keeps the rest
  /// for the next reconnect; an edit the server rejects for good (item
  /// deleted, invalid) is dropped so it cannot block the queue.
  Future<void> sync() async {
    final repo = ref.read(inventoryRepositoryProvider);
    for (final item in state.values.toList()) {
      try {
        await repo.save(item);
      } on StateError {
        // Item no longer exists on the server.
      } on ArgumentError {
        // Rejected by validation; retrying cannot help.
      } catch (_) {
        return;
      }
      // Re-edited while sending? Keep the newer one queued.
      if (identical(state[item.itemId], item)) {
        state = {...state}..remove(item.itemId);
        _persist();
      }
    }
  }

  void _persist() => ref
      .read(localStoreProvider)
      .write(
        _key,
        jsonEncode(encodeAll(state.values.toList(), (i) => i.toJson())),
      );
}

final pendingStockProvider =
    NotifierProvider<PendingStock, Map<String, InventoryItem>>(
      PendingStock.new,
    );

/// Follows the device connection; starts online, and stays online where the
/// connectivity plugin is missing.
class Online extends Notifier<bool> {
  @override
  bool build() {
    final sub = ref
        .watch(connectivityProvider)
        .listen((up) => state = up, onError: (Object _) {});
    ref.onDispose(sub.cancel);
    return true;
  }

  void set(bool value) => state = value;
}

final onlineProvider = NotifierProvider<Online, bool>(Online.new);
