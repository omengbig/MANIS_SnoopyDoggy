import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/appointment.dart';
import '../models/customer.dart';
import '../models/customer_message.dart';
import '../models/enums.dart';
import '../models/inventory_item.dart';
import '../models/sale.dart';
import '../models/service.dart';
import 'repositories.dart';
import '../providers/data_providers.dart';

/// Watches Supabase Realtime changes on `public.appointments` and invalidates
/// every booking list whenever a booking is inserted, updated, or deleted.
/// Defaults to a no-op in mock/test mode; overridden in `main.dart` when
/// Supabase is initialized.
final appointmentsRealtimeProvider = Provider<void>((ref) {});

Provider<void> supabaseAppointmentsRealtimeProvider(SupabaseClient client) {
  return Provider<void>((ref) {
    final channel = client
        .channel('appointments-realtime')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'appointments',
          callback: (_) => invalidateAllBookings(ref),
        )
        .subscribe();

    ref.onDispose(() {
      client.removeChannel(channel);
    });
  });
}

class SupabaseAppointmentRepository implements AppointmentRepository {
  SupabaseAppointmentRepository(this._client);

  final SupabaseClient _client;
  static const _table = 'appointments';
  static const _baseColumns =
      'appointment_id, customer_id, service_id, start_at, end_at, status, '
      'booking_source, created_at';
  static const _requestColumns = 'requested_start_at, requested_end_at';

  /// False until the reschedule migration adds `requested_start_at` and
  /// `requested_end_at`; the app keeps working without them.
  bool _hasRequestColumns = true;

  String get _columns =>
      _hasRequestColumns ? '$_baseColumns, $_requestColumns' : _baseColumns;

  /// Runs [query] and, if the request columns don't exist yet, again
  /// without them.
  Future<T> _read<T>(Future<T> Function(String columns) query) async {
    try {
      return await query(_columns);
    } on PostgrestException catch (e) {
      if (!_hasRequestColumns || !_isMissingRequestColumn(e)) rethrow;
      _hasRequestColumns = false;
      return query(_columns);
    }
  }

  static bool _isMissingRequestColumn(PostgrestException e) =>
      (e.code == '42703' || e.code == 'PGRST204') &&
      e.message.contains('requested_');

  @override
  Future<List<Appointment>> forDay(DateTime mytDay) async {
    final startUtc = DateTime.utc(
      mytDay.year,
      mytDay.month,
      mytDay.day,
    ).subtract(const Duration(hours: 8));
    final endUtc = startUtc.add(const Duration(days: 1));
    final rows = await _read(
      (columns) => _client
          .from(_table)
          .select(columns)
          .gte('start_at', startUtc.toIso8601String())
          .lt('start_at', endUtc.toIso8601String())
          .order('start_at'),
    );
    return [for (final r in rows) _fromJson(r)];
  }

  @override
  Future<List<Appointment>> pending() async {
    final rows = await _read(
      (columns) => _client
          .from(_table)
          .select(columns)
          // Same spellings as AppointmentStatus.parse; `*` is PostgREST's `%`.
          .or(
            'status.ilike.pending,'
            'status.ilike.*cancel*request*,'
            'status.ilike.*pending*cancel*,'
            'status.ilike.*reschedul*',
          )
          .order('start_at'),
    );
    return [for (final r in rows) _fromJson(r)];
  }

  @override
  Future<List<Appointment>> forCustomer(String customerId) async {
    final rows = await _read(
      (columns) => _client
          .from(_table)
          .select(columns)
          .eq('customer_id', customerId)
          .order('start_at', ascending: false),
    );
    return [for (final r in rows) _fromJson(r)];
  }

  @override
  Future<Appointment> byId(String appointmentId) async {
    final row = await _rowById(appointmentId);
    if (row == null) throw StateError('Appointment not found.');
    return _fromJson(row);
  }

  Future<Map<String, dynamic>?> _rowById(String appointmentId) => _read(
    (columns) => _client
        .from(_table)
        .select(columns)
        .eq('appointment_id', appointmentId)
        .maybeSingle(),
  );

  /// Bookings using a slot on [startAt]'s Malaysian day (completed visits
  /// included), except [excludeId].
  Future<List<Appointment>> _activeOnDay(
    DateTime startAt, {
    String? excludeId,
  }) async {
    final mytStart = startAt.toUtc().add(const Duration(hours: 8));
    final mytDay = DateTime.utc(mytStart.year, mytStart.month, mytStart.day);
    return [
      for (final a in await forDay(mytDay))
        if (a.status.usesSlot && a.appointmentId != excludeId) a,
    ];
  }

  /// BR-03: throws [StateError] when [startAt]–[endAt] overlaps [active].
  static void _checkOverlap(
    List<Appointment> active,
    DateTime startAt,
    DateTime endAt,
  ) {
    final overlaps = active.any(
      (a) => startAt.isBefore(a.endAt) && endAt.isAfter(a.startAt),
    );
    if (overlaps) {
      throw StateError('This time overlaps an existing booking.');
    }
  }

  /// The database's own BR-03 check (exclusion constraint) refused a write
  /// another device made first.
  static bool _isOverlapConflict(PostgrestException e) => e.code == '23P01';

  @override
  Future<Appointment> createManualBooking({
    required String customerId,
    required String serviceId,
    required DateTime startAt,
    required DateTime endAt,
  }) async {
    final active = await _activeOnDay(startAt);
    if (active.length >= dailyCap) {
      throw StateError('This day has reached the $dailyCap-booking daily cap.');
    }
    _checkOverlap(active, startAt, endAt);
    try {
      final row = await _read(
        (columns) => _client
            .from(_table)
            .insert({
              'customer_id': customerId,
              'service_id': serviceId,
              'start_at': startAt.toUtc().toIso8601String(),
              'end_at': endAt.toUtc().toIso8601String(),
              'status': AppointmentStatus.confirmed.label,
              'booking_source': 'Manual Booking',
            })
            .select(columns)
            .single(),
      );
      return _fromJson(row);
    } on PostgrestException catch (e) {
      if (_isOverlapConflict(e)) {
        throw StateError('This time overlaps an existing booking.');
      }
      rethrow;
    }
  }

  @override
  Future<bool> hasBookings(String serviceId) async {
    final rows = await _client
        .from(_table)
        .select('appointment_id')
        .eq('service_id', serviceId)
        .limit(1);
    return rows.isNotEmpty;
  }

  @override
  Future<Appointment> changeStatus(
    String appointmentId,
    AppointmentStatus next,
  ) async {
    final existingRow = await _rowById(appointmentId);
    if (existingRow == null) throw StateError('Appointment not found.');
    final updated = _fromJson(existingRow).moveTo(next);
    try {
      return await _save(existingRow, {
        'status': updated.status.label,
        // Leaving a reschedule request drops the requested time.
        if (_hasRequestColumns && updated.requestedStartAt == null) ...{
          'requested_start_at': null,
          'requested_end_at': null,
        },
      });
    } on PostgrestException catch (e) {
      // e.g. accepting a request whose time another booking already holds.
      if (_isOverlapConflict(e)) throw const SlotTakenException();
      rethrow;
    }
  }

  @override
  Future<Appointment> approveReschedule(String appointmentId) async {
    final existingRow = await _rowById(appointmentId);
    if (existingRow == null) throw StateError('Appointment not found.');
    final moved = _fromJson(existingRow).rescheduled();
    // BR-03 against everyone else; this booking's old time is freed by the
    // same update, since the row itself moves.
    final active = await _activeOnDay(moved.startAt, excludeId: appointmentId);
    try {
      _checkOverlap(active, moved.startAt, moved.endAt);
    } on StateError {
      throw const SlotTakenException();
    }
    try {
      return await _save(existingRow, {
        'status': moved.status.label,
        'start_at': moved.startAt.toIso8601String(),
        'end_at': moved.endAt.toIso8601String(),
        'requested_start_at': null,
        'requested_end_at': null,
      });
    } on PostgrestException catch (e) {
      if (_isOverlapConflict(e)) throw const SlotTakenException();
      rethrow;
    }
  }

  /// Writes [values] only if nobody else (bot, another device) changed the
  /// status meanwhile, so BR-07 holds across clients.
  Future<Appointment> _save(
    Map<String, dynamic> existingRow,
    Map<String, Object?> values,
  ) async {
    final appointmentId = existingRow['appointment_id'].toString();
    final savedRow = await _read(
      (columns) => _client
          .from(_table)
          .update(values)
          .eq('appointment_id', appointmentId)
          .eq('status', existingRow['status'] as Object)
          .select(columns)
          .maybeSingle(),
    );
    if (savedRow == null) {
      final now = await _client
          .from(_table)
          .select('status')
          .eq('appointment_id', appointmentId)
          .maybeSingle();
      if (now != null && now['status'] == existingRow['status']) {
        // Row unchanged yet nothing updated: RLS refused the write (e.g. the
        // session expired). Not a BR-07 conflict, so don't say "already
        // updated".
        throw const PostgrestException(
          message: 'Update refused by RLS.',
          code: '42501',
        );
      }
      throw StateError('Appointment was changed elsewhere.');
    }
    return _fromJson(savedRow);
  }

  static Appointment _fromJson(Map<String, dynamic> j) {
    final startAt = DateTime.parse(j['start_at'].toString()).toUtc();
    final rawEnd = j['end_at']?.toString();
    final endAt = (rawEnd == null || rawEnd.isEmpty)
        ? startAt.add(const Duration(minutes: minDuration))
        : DateTime.parse(rawEnd).toUtc();
    final rawCreated = j['created_at']?.toString();
    final rawSource = j['booking_source']?.toString().trim() ?? '';
    return Appointment(
      appointmentId: j['appointment_id'].toString(),
      customerId: j['customer_id']?.toString(),
      serviceId: j['service_id'].toString(),
      startAt: startAt,
      endAt: endAt,
      createdAt: rawCreated == null ? null : DateTime.tryParse(rawCreated),
      status: AppointmentStatus.parse(j['status']),
      bookingSource: rawSource.isNotEmpty ? rawSource : 'WhatsApp',
      requestedStartAt: _utcOrNull(j['requested_start_at']),
      requestedEndAt: _utcOrNull(j['requested_end_at']),
    );
  }

  static DateTime? _utcOrNull(Object? raw) => switch (raw?.toString()) {
    final String v when v.isNotEmpty => DateTime.tryParse(v)?.toUtc(),
    _ => null,
  };
}

class SupabaseCustomerRepository implements CustomerRepository {
  SupabaseCustomerRepository(this._client);

  @override
  Future<Customer> findOrCreate({
    required String name,
    required String whatsappPhone,
  }) async {
    final cleanName = name.trim();
    final cleanPhone = whatsappPhone.trim();
    if (cleanName.isEmpty) throw ArgumentError('Customer name is required.');
    if (cleanPhone.isEmpty) throw ArgumentError('WhatsApp number is required.');

    final existing = await _client
        .from('customers')
        .select(_columns)
        .eq('whatsapp_phone', cleanPhone)
        .maybeSingle();
    if (existing != null) {
      final id = existing['customer_id'].toString();
      final profiles = await _profiles(
        _client
            .from('customer_profiles')
            .select(_profileColumns)
            .eq('customer_id', id),
      );
      return _customer(existing, profiles);
    }

    final created = await _client
        .from('customers')
        .insert({'name': cleanName, 'whatsapp_phone': cleanPhone})
        .select(_columns)
        .single();
    return _customer(created, const {});
  }

  final SupabaseClient _client;
  static const _columns = 'customer_id, whatsapp_phone, name';
  static const _profileColumns =
      'customer_id, preferred_nail_shape, allergy_alert, treatment_notes';

  @override
  Future<List<Customer>> byIds(Set<String> customerIds) async {
    if (customerIds.isEmpty) return const [];
    final ids = customerIds.toList();
    final (rows, profiles) = await (
      _client.from('customers').select(_columns).inFilter('customer_id', ids),
      _profiles(
        _client
            .from('customer_profiles')
            .select(_profileColumns)
            .inFilter('customer_id', ids),
      ),
    ).wait;
    return [for (final r in rows) _customer(r, profiles)];
  }

  @override
  Future<List<Customer>> all() async {
    final (rows, profiles) = await (
      _client
          .from('customers')
          .select(_columns)
          .order('name', nullsFirst: false),
      _profiles(_client.from('customer_profiles').select(_profileColumns)),
    ).wait;
    return [for (final r in rows) _customer(r, profiles)];
  }

  @override
  Future<void> saveProfile(String customerId, CustomerProfile profile) async {
    String? clean(String? v) => (v?.trim().isEmpty ?? true) ? null : v!.trim();
    // customer_id is unique, so this updates the row or creates it
    // (profile_id comes from the column default).
    await _client.from('customer_profiles').upsert({
      'customer_id': customerId,
      'preferred_nail_shape': clean(profile.preferredNailShape),
      'allergy_alert': clean(profile.allergyAlert),
      'treatment_notes': clean(profile.treatmentNotes),
    }, onConflict: 'customer_id');
  }

  @override
  Future<Customer> save(Customer customer) async {
    final name = customer.name.trim();
    if (name.isEmpty) {
      throw ArgumentError('Customer name is required.');
    }
    final phone = customer.whatsappPhone.trim();
    if (phone.isEmpty) {
      throw ArgumentError('WhatsApp number is required.');
    }
    await _client
        .from('customers')
        .update({'name': name, 'whatsapp_phone': phone})
        .eq('customer_id', customer.customerId)
        .select('customer_id')
        .single();
    await saveProfile(customer.customerId, customer.profile);
    return Customer(
      customerId: customer.customerId,
      whatsappPhone: phone,
      name: name,
      profile: customer.profile,
    );
  }

  @override
  Future<void> delete(String customerId) async {
    await _client
        .from('customer_profiles')
        .delete()
        .eq('customer_id', customerId);
    await _client.from('chat_messages').delete().eq('customer_id', customerId);
    try {
      await _client
          .from('notifications')
          .update({'customer_id': null})
          .eq('customer_id', customerId);
    } on PostgrestException catch (e) {
      // Tolerate deployments without a notifications table.
      if (e.code != 'PGRST205' && e.code != '42P01') rethrow;
    }
    // `appointments.customer_id` is nullable: detaching preserves historical
    // bookings and sales ledger rows without violating foreign keys.
    await _client
        .from('appointments')
        .update({'customer_id': null})
        .eq('customer_id', customerId);
    await _client.from('customers').delete().eq('customer_id', customerId);
  }

  /// A separate query, not an embed, so RLS on customer_profiles (admin-only)
  /// or a failed request leaves the rest of the screen usable. Null means the
  /// profiles could not be loaded, which is not the same as having none (D11).
  static Future<Map<String, CustomerProfile>?> _profiles(
    Future<List<Map<String, dynamic>>> query,
  ) async {
    final List<Map<String, dynamic>> rows;
    try {
      rows = await query;
    } catch (_) {
      return null;
    }
    return {
      for (final p in rows)
        p['customer_id'].toString(): CustomerProfile(
          preferredNailShape: p['preferred_nail_shape']?.toString(),
          allergyAlert: p['allergy_alert']?.toString(),
          treatmentNotes: p['treatment_notes']?.toString(),
        ),
    };
  }

  static Customer _customer(
    Map<String, dynamic> r,
    Map<String, CustomerProfile>? profiles,
  ) {
    final id = r['customer_id'].toString();
    final phone = (r['whatsapp_phone'] ?? '').toString();
    final name = r['name']?.toString().trim() ?? '';
    return Customer(
      customerId: id,
      whatsappPhone: phone,
      // `name` is nullable: bot-created customers may only have a number.
      name: name.isNotEmpty ? name : (phone.isNotEmpty ? phone : 'Customer'),
      profile: profiles == null
          ? const CustomerProfile.unavailable()
          : profiles[id] ?? const CustomerProfile(),
    );
  }
}

class SupabaseSalesRepository implements SalesRepository {
  SupabaseSalesRepository(this._client);

  final SupabaseClient _client;

  static const _columns =
      'sale_id, appointment_id, service_type, amount_rm, payment_method, '
      'paid_at';

  @override
  Future<List<Sale>> forMonth(DateTime mytMonth) async {
    const myt = Duration(hours: 8);
    final startUtc = DateTime.utc(mytMonth.year, mytMonth.month).subtract(myt);
    final endUtc = DateTime.utc(
      mytMonth.year,
      mytMonth.month + 1,
    ).subtract(myt);
    final rows = await _client
        .from('sales')
        .select(
          'sale_id, appointment_id, service_type, amount_rm, payment_method, '
          'paid_at',
        )
        .gte('paid_at', startUtc.toIso8601String())
        .lt('paid_at', endUtc.toIso8601String())
        .order('paid_at');
    // The appointment's service is authoritative; sales.service_type (a uuid)
    // is the fallback for sales whose appointment is gone.
    final appointmentIds = {
      for (final r in rows)
        if (r['appointment_id'] != null) r['appointment_id'].toString(),
    };
    final serviceOf = <String, String>{};
    if (appointmentIds.isNotEmpty) {
      final appts = await _client
          .from('appointments')
          .select('appointment_id, service_id')
          .inFilter('appointment_id', appointmentIds.toList());
      for (final a in appts) {
        serviceOf[a['appointment_id'].toString()] = a['service_id'].toString();
      }
    }
    return [
      for (final r in rows)
        Sale(
          saleId: r['sale_id'].toString(),
          appointmentId: (r['appointment_id'] ?? '').toString(),
          serviceId:
              serviceOf[r['appointment_id']?.toString()] ??
              r['service_type']?.toString(),
          amountRm: double.tryParse((r['amount_rm'] ?? 0).toString()) ?? 0,
          paymentMethod: PaymentMethod.parse(r['payment_method']),
          paidAt: DateTime.parse(r['paid_at'].toString()).toUtc(),
        ),
    ];
  }

  @override
  Future<List<Sale>> forCustomer(String customerId) async {
    final appts = await _client
        .from('appointments')
        .select('appointment_id, service_id')
        .eq('customer_id', customerId);
    if (appts.isEmpty) return const [];
    final serviceOf = {
      for (final a in appts)
        a['appointment_id'].toString(): a['service_id'].toString(),
    };
    final rows = await _client
        .from('sales')
        .select(_columns)
        .inFilter('appointment_id', serviceOf.keys.toList())
        .order('paid_at', ascending: false);
    return [for (final r in rows) _fromJson(r, serviceOf)];
  }

  static Sale _fromJson(
    Map<String, dynamic> r,
    Map<String, String> serviceOf,
  ) => Sale(
    saleId: r['sale_id'].toString(),
    appointmentId: (r['appointment_id'] ?? '').toString(),
    serviceId:
        serviceOf[r['appointment_id']?.toString()] ??
        r['service_type']?.toString(),
    amountRm: double.tryParse((r['amount_rm'] ?? 0).toString()) ?? 0,
    paymentMethod: PaymentMethod.parse(r['payment_method']),
    paidAt: DateTime.parse(r['paid_at'].toString()).toUtc(),
  );

  @override
  Future<Sale> record(Sale sale) async {
    final row = await _client
        .from('sales')
        .insert({
          'appointment_id': sale.appointmentId,
          // `service_type` holds the service's uuid, as forMonth reads it.
          'service_type': sale.serviceId,
          'amount_rm': sale.amountRm,
          'payment_method': sale.paymentMethod?.label,
          'paid_at': sale.paidAt.toIso8601String(),
        })
        .select('sale_id')
        .single();
    return Sale(
      saleId: row['sale_id'].toString(),
      appointmentId: sale.appointmentId,
      serviceId: sale.serviceId,
      amountRm: sale.amountRm,
      paymentMethod: sale.paymentMethod,
      paidAt: sale.paidAt,
    );
  }
}

class SupabaseCustomerMessageRepository implements CustomerMessageRepository {
  SupabaseCustomerMessageRepository(this._client);

  final SupabaseClient _client;
  static const _table = 'customer_message_requests';

  @override
  Future<String> request(
    String appointmentId,
    CustomerMessageEvent event,
  ) async {
    try {
      final row = await _client
          .from(_table)
          .insert({'appointment_id': appointmentId, 'event': event.value})
          .select('id')
          .single();
      return row['id'].toString();
    } on PostgrestException catch (e) {
      // 23505: the same message is still queued; follow that one.
      if (e.code != '23505') rethrow;
      final open = await _client
          .from(_table)
          .select('id')
          .eq('appointment_id', appointmentId)
          .eq('event', event.value)
          .inFilter('status', ['waiting', 'sending'])
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (open == null) rethrow;
      return open['id'].toString();
    }
  }

  @override
  Future<MessageStatus> status(String requestId) async {
    final row = await _client
        .from(_table)
        .select('status, reason')
        .eq('id', requestId)
        .single();
    return MessageStatus(
      MessageState.parse(row['status']),
      row['reason']?.toString(),
    );
  }
}

class SupabaseDesignRepository implements DesignRepository {
  SupabaseDesignRepository(this._client);

  final SupabaseClient _client;
  static const _table = 'designs';

  @override
  Future<Map<String, Design>> designsForSales(Iterable<String> saleIds) async {
    final ids = {
      for (final id in saleIds)
        if (id.isNotEmpty) id,
    };
    if (ids.isEmpty) return const {};
    final rows = await _client
        .from(_table)
        .select(
          'design_id, sale_id, service_id, gel_polish_used, colour_code, '
          'add_on, image_url, cloudinary_public_id, is_public',
        )
        .inFilter('sale_id', ids.toList());
    return {
      for (final r in rows)
        if (r['sale_id'] case final saleId?)
          saleId.toString(): Design(
            designId: r['design_id'].toString(),
            serviceId: r['service_id']?.toString() ?? '',
            gelPolishUsed: r['gel_polish_used']?.toString() ?? '',
            colourCode: r['colour_code']?.toString() ?? '',
            addOn: r['add_on']?.toString(),
            imageUrl: r['image_url']?.toString() ?? '',
            cloudinaryPublicId: r['cloudinary_public_id']?.toString() ?? '',
            isPublic: r['is_public'] == true,
            saleId: saleId.toString(),
          ),
    };
  }

  @override
  Future<Design> create(Design design) async {
    final row = await _client
        .from(_table)
        .insert({
          'sale_id': design.saleId,
          'service_id': design.serviceId,
          'gel_polish_used': design.gelPolishUsed,
          'colour_code': design.colourCode,
          'add_on': design.addOn,
          'image_url': design.imageUrl,
          'cloudinary_public_id': design.cloudinaryPublicId,
          'is_public': design.isPublic,
        })
        .select('design_id')
        .single();
    return Design(
      designId: row['design_id'].toString(),
      serviceId: design.serviceId,
      gelPolishUsed: design.gelPolishUsed,
      colourCode: design.colourCode,
      addOn: design.addOn,
      imageUrl: design.imageUrl,
      cloudinaryPublicId: design.cloudinaryPublicId,
      isPublic: design.isPublic,
      saleId: design.saleId,
    );
  }
}

class SupabaseInventoryRepository implements InventoryRepository {
  SupabaseInventoryRepository(this._client);

  final SupabaseClient _client;
  static const _table = 'inventory_items';

  @override
  Future<List<InventoryItem>> all() async {
    final rows = await _client.from(_table).select().order('name');
    return [for (final r in rows) _fromJson(r)];
  }

  @override
  Future<InventoryItem> save(InventoryItem item) async {
    if (item.quantity < 0 || item.reorderLevel < 0) {
      throw ArgumentError('Stock cannot go below 0.');
    }
    final name = item.name.trim(), unit = item.unit.trim();
    if (name.isEmpty || unit.isEmpty) {
      throw ArgumentError('Name and unit are required.');
    }
    final payload = {
      'name': name,
      'unit': unit,
      'quantity': item.quantity,
      'reorder_level': item.reorderLevel,
    };
    final row = item.itemId.isEmpty
        ? await _client.from(_table).insert(payload).select().single()
        : await _client
              .from(_table)
              .update(payload)
              .eq('item_id', item.itemId)
              .select()
              .single();
    return _fromJson(row);
  }

  @override
  Future<void> deductUsage(String serviceId) async {
    final usage = await _client
        .from('service_item_usage')
        .select('item_id, quantity_used')
        .eq('service_id', serviceId);
    if (usage.isEmpty) return;
    final used = <String, int>{
      for (final u in usage)
        u['item_id'].toString(): (u['quantity_used'] as num?)?.toInt() ?? 0,
    };
    final items = await _client
        .from(_table)
        .select('item_id, quantity')
        .inFilter('item_id', used.keys.toList());
    // shortcut: read-then-write per item, so two completions at the same
    // moment can both read the old quantity; use an RPC if that matters.
    for (final i in items) {
      final id = i['item_id'].toString();
      final left = ((i['quantity'] as num?)?.toInt() ?? 0) - used[id]!;
      await _client
          .from(_table)
          .update({'quantity': left < 0 ? 0 : left})
          .eq('item_id', id);
    }
  }

  @override
  Future<void> delete(String itemId) async {
    await _client.from('service_item_usage').delete().eq('item_id', itemId);
    await _client.from(_table).delete().eq('item_id', itemId);
  }

  static InventoryItem _fromJson(Map<String, dynamic> j) => InventoryItem(
    itemId: j['item_id'].toString(),
    name: (j['name'] ?? '').toString(),
    unit: (j['unit'] ?? '').toString(),
    quantity: (j['quantity'] as num?)?.toInt() ?? 0,
    reorderLevel: (j['reorder_level'] as num?)?.toInt() ?? 0,
  );
}

class SupabaseServiceRepository implements ServiceRepository {
  SupabaseServiceRepository(this._client);

  final SupabaseClient _client;
  static const _table = 'services';

  @override
  Future<List<Service>> all() async {
    final rows = await _client
        .from(_table)
        .select(
          'service_id, name, service_type, price_rm, duration_max, is_active',
        )
        .order('service_type')
        .order('name');
    return [for (final r in rows) _fromJson(r)];
  }

  @override
  Future<Service> save(Service service) async {
    final payload = {
      'name': service.name,
      'service_type': service.serviceType,
      'price_rm': service.priceRm,
      'duration_max': service.durationMax,
      'is_active': service.isActive,
    };
    final row = service.serviceId.isEmpty
        ? await _client.from(_table).insert(payload).select().single()
        : await _client
              .from(_table)
              .update(payload)
              .eq('service_id', service.serviceId)
              .select()
              .single();
    return _fromJson(row);
  }

  @override
  Future<bool> delete(String serviceId) async {
    final used = await _client
        .from('appointments')
        .select('appointment_id')
        .eq('service_id', serviceId)
        .limit(1);
    if (used.isNotEmpty) {
      await _client
          .from(_table)
          .update({'is_active': false})
          .eq('service_id', serviceId);
      return false;
    }
    await _client.from(_table).delete().eq('service_id', serviceId);
    return true;
  }

  static Service _fromJson(Map<String, dynamic> j) => Service(
    serviceId: j['service_id'].toString(),
    name: (j['name'] ?? '').toString(),
    serviceType: (j['service_type'] ?? '').toString(),
    // `numeric` arrives as num or, for large values, as a string.
    priceRm: double.tryParse((j['price_rm'] ?? 0).toString()) ?? 0,
    durationMax: (j['duration_max'] as num?)?.toInt() ?? minDuration,
    isActive: j['is_active'] as bool? ?? true,
  );
}
