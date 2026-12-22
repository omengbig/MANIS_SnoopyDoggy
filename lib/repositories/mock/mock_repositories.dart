import '../../models/appointment.dart';
import '../../models/customer.dart';
import '../../models/customer_message.dart';
import '../../models/enums.dart';
import '../../models/inventory_item.dart';
import '../../models/sale.dart';
import '../../models/service.dart';
import '../../core/utils/formatters.dart';
import '../repositories.dart';
import 'seed.dart';

/// Small delay so loading states are visible in the demo. Tests set it to
/// zero because pumpAndSettle does not wait for timers.
var mockLatency = const Duration(milliseconds: 250);
Future<void> _wait() =>
    mockLatency == Duration.zero ? Future.value() : Future.delayed(mockLatency);

class MockAuthRepository implements AuthRepository {
  MockAuthRepository({this.signedIn = false});
  bool signedIn;

  @override
  bool get isSignedIn => signedIn;

  @override
  Future<void> signIn(String email, String password) async {
    await _wait();
    if (email.toLowerCase() != mockOwnerEmail ||
        password != mockOwnerPassword) {
      throw const AuthFailure(AuthFailureKind.invalidCredentials);
    }
    signedIn = true;
  }

  @override
  Future<bool> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    await _wait();
    if (email.toLowerCase() == mockOwnerEmail) {
      throw const AuthFailure(AuthFailureKind.emailTaken);
    }
    signedIn = true;
    return true;
  }

  @override
  Future<void> signOut() async => signedIn = false;
}

class MockAppointmentRepository implements AppointmentRepository {
  MockAppointmentRepository([List<Appointment>? items])
    : _items = List.of(items ?? seedAppointments());
  final List<Appointment> _items;
  var _nextId = 100;

  @override
  Future<Appointment> createManualBooking({
    required String customerId,
    required String serviceId,
    required DateTime startAt,
    required DateTime endAt,
  }) async {
    await _wait();
    final mytStart = startAt.toUtc().add(const Duration(hours: 8));
    final mytDay = DateTime.utc(mytStart.year, mytStart.month, mytStart.day);
    final active = [
      for (final a in _items)
        if (isSameMytDay(a.startAt, mytDay) && a.status.usesSlot) a,
    ];
    if (active.length >= dailyCap) {
      throw StateError('This day has reached the $dailyCap-booking daily cap.');
    }
    final overlaps = active.any(
      (a) => startAt.isBefore(a.endAt) && endAt.isAfter(a.startAt),
    );
    if (overlaps) {
      throw StateError('This time overlaps an existing booking.');
    }
    final created = Appointment(
      appointmentId: 'appt-${_nextId++}',
      customerId: customerId,
      serviceId: serviceId,
      startAt: startAt.toUtc(),
      endAt: endAt.toUtc(),
      createdAt: DateTime.now().toUtc(),
      status: AppointmentStatus.confirmed,
      bookingSource: 'Manual Booking',
    );
    _items.add(created);
    return created;
  }

  @override
  Future<List<Appointment>> forDay(DateTime mytDay) async {
    await _wait();
    return [
      for (final a in _items)
        if (isSameMytDay(a.startAt, mytDay)) a,
    ];
  }

  @override
  Future<List<Appointment>> pending() async {
    await _wait();
    return [
      for (final a in _items)
        if (a.status.needsOwner) a,
    ];
  }

  @override
  Future<List<Appointment>> forCustomer(String customerId) async {
    await _wait();
    return [
      for (final a in _items)
        if (a.customerId == customerId) a,
    ]..sort((a, b) => b.startAt.compareTo(a.startAt));
  }

  @override
  Future<Appointment> byId(String appointmentId) async {
    await _wait();
    return _items.firstWhere(
      (a) => a.appointmentId == appointmentId,
      orElse: () => throw StateError('Appointment not found.'),
    );
  }

  @override
  Future<bool> hasBookings(String serviceId) async {
    await _wait();
    return _items.any((a) => a.serviceId == serviceId);
  }

  @override
  Future<Appointment> changeStatus(
    String appointmentId,
    AppointmentStatus next,
  ) async {
    await _wait();
    final i = _items.indexWhere((a) => a.appointmentId == appointmentId);
    if (i < 0) throw StateError('Appointment not found.');
    return _items[i] = _items[i].moveTo(next);
  }

  @override
  Future<Appointment> approveReschedule(String appointmentId) async {
    await _wait();
    final i = _items.indexWhere((a) => a.appointmentId == appointmentId);
    if (i < 0) throw StateError('Appointment not found.');
    final moved = _items[i].rescheduled();
    final clash = _items.any(
      (a) =>
          a.appointmentId != appointmentId &&
          a.status.usesSlot &&
          moved.startAt.isBefore(a.endAt) &&
          moved.endAt.isAfter(a.startAt),
    );
    if (clash) throw const SlotTakenException();
    return _items[i] = moved;
  }
}

class MockCustomerRepository implements CustomerRepository {
  MockCustomerRepository([List<Customer>? items])
    : _items = List.of(items ?? seedCustomers);
  final List<Customer> _items;
  var _nextId = 100;

  @override
  Future<Customer> findOrCreate({
    required String name,
    required String whatsappPhone,
  }) async {
    await _wait();
    final cleanName = name.trim();
    final cleanPhone = whatsappPhone.trim();
    if (cleanName.isEmpty) throw ArgumentError('Customer name is required.');
    if (cleanPhone.isEmpty) throw ArgumentError('WhatsApp number is required.');
    for (final c in _items) {
      if (c.whatsappPhone.trim() == cleanPhone) return c;
    }
    final created = Customer(
      customerId: 'cust-${_nextId++}',
      whatsappPhone: cleanPhone,
      name: cleanName,
    );
    _items.add(created);
    return created;
  }

  @override
  Future<List<Customer>> byIds(Set<String> customerIds) async {
    if (customerIds.isEmpty) return const [];
    await _wait();
    return [
      for (final c in _items)
        if (customerIds.contains(c.customerId)) c,
    ];
  }

  @override
  Future<List<Customer>> all() async {
    await _wait();
    return List.of(_items)..sort((a, b) => a.name.compareTo(b.name));
  }

  @override
  Future<void> saveProfile(String customerId, CustomerProfile profile) async {
    await _wait();
    final i = _items.indexWhere((c) => c.customerId == customerId);
    if (i < 0) throw StateError('Customer not found.');
    final c = _items[i];
    _items[i] = Customer(
      customerId: c.customerId,
      whatsappPhone: c.whatsappPhone,
      name: c.name,
      profile: profile,
    );
  }

  @override
  Future<Customer> save(Customer customer) async {
    await _wait();
    final name = customer.name.trim();
    if (name.isEmpty) {
      throw ArgumentError('Customer name is required.');
    }
    if (customer.whatsappPhone.trim().isEmpty) {
      throw ArgumentError('WhatsApp number is required.');
    }
    final i = _items.indexWhere((c) => c.customerId == customer.customerId);
    if (i < 0) throw StateError('Customer not found.');
    final updated = Customer(
      customerId: customer.customerId,
      whatsappPhone: customer.whatsappPhone.trim(),
      name: name,
      profile: customer.profile,
    );
    _items[i] = updated;
    return updated;
  }

  @override
  Future<void> delete(String customerId) async {
    await _wait();
    final i = _items.indexWhere((c) => c.customerId == customerId);
    if (i < 0) throw StateError('Customer not found.');
    _items.removeAt(i);
  }
}

/// No bot in mock mode: every message counts as sent at once.
class MockCustomerMessageRepository implements CustomerMessageRepository {
  final requests = <(String, CustomerMessageEvent)>[];

  @override
  Future<String> request(
    String appointmentId,
    CustomerMessageEvent event,
  ) async {
    requests.add((appointmentId, event));
    return 'msg-${requests.length}';
  }

  @override
  Future<MessageStatus> status(String requestId) async =>
      const MessageStatus(MessageState.sent);
}

class MockDesignRepository implements DesignRepository {
  MockDesignRepository([List<Design>? items]) : items = List.of(items ?? []);

  final List<Design> items;
  var _nextId = 1;

  @override
  Future<Map<String, Design>> designsForSales(Iterable<String> saleIds) async {
    await _wait();
    final wanted = saleIds.toSet();
    return {
      for (final d in items)
        if (d.saleId case final id? when wanted.contains(id)) id: d,
    };
  }

  @override
  Future<Design> create(Design design) async {
    await _wait();
    final saved = Design(
      designId: 'design-${_nextId++}',
      serviceId: design.serviceId,
      gelPolishUsed: design.gelPolishUsed,
      colourCode: design.colourCode,
      addOn: design.addOn,
      imageUrl: design.imageUrl,
      cloudinaryPublicId: design.cloudinaryPublicId,
      isPublic: design.isPublic,
      saleId: design.saleId,
    );
    items.add(saved);
    return saved;
  }
}

class MockSalesRepository implements SalesRepository {
  MockSalesRepository([List<Sale>? items, AppointmentRepository? appointments])
    : _items = List.of(items ?? seedSales()),
      _appointments = appointments;

  final List<Sale> _items;
  final AppointmentRepository? _appointments;
  var _nextId = 100;

  @override
  Future<List<Sale>> forMonth(DateTime mytMonth) async {
    await _wait();
    return [
      for (final s in _items)
        if (mytMonthOf(s.paidAt) == mytMonth) s,
    ];
  }

  @override
  Future<List<Sale>> forCustomer(String customerId) async {
    await _wait();
    final appts = _appointments;
    if (appts == null) return const [];
    final ids = {
      for (final a in await appts.forCustomer(customerId)) a.appointmentId,
    };
    return [
      for (final s in _items.reversed)
        if (ids.contains(s.appointmentId)) s,
    ];
  }

  @override
  Future<Sale> record(Sale sale) async {
    await _wait();
    final added = Sale(
      saleId: 'sale-${_nextId++}',
      appointmentId: sale.appointmentId,
      serviceId: sale.serviceId,
      amountRm: sale.amountRm,
      paymentMethod: sale.paymentMethod,
      paidAt: sale.paidAt,
    );
    _items.add(added);
    return added;
  }
}

class MockServiceRepository implements ServiceRepository {
  MockServiceRepository(this._appointments, [List<Service>? items])
    : _items = List.of(items ?? seedServices());
  final AppointmentRepository _appointments;
  final List<Service> _items;
  var _nextId = 100;

  @override
  Future<List<Service>> all() async {
    await _wait();
    return List.of(_items);
  }

  @override
  Future<Service> save(Service service) async {
    await _wait();
    if (service.serviceId.isEmpty) {
      final added = Service(
        serviceId: 'svc-${_nextId++}',
        name: service.name,
        serviceType: service.serviceType,
        priceRm: service.priceRm,
        durationMax: service.durationMax,
        isActive: service.isActive,
      );
      _items.add(added);
      return added;
    }
    final i = _items.indexWhere((s) => s.serviceId == service.serviceId);
    if (i < 0) throw StateError('Service not found.');
    return _items[i] = service;
  }

  @override
  Future<bool> delete(String serviceId) async {
    final booked = await _appointments.hasBookings(serviceId);
    final i = _items.indexWhere((s) => s.serviceId == serviceId);
    if (i < 0) throw StateError('Service not found.');
    if (booked) {
      _items[i] = _items[i].copyWith(isActive: false);
      return false;
    }
    _items.removeAt(i);
    return true;
  }
}

class MockInventoryRepository implements InventoryRepository {
  MockInventoryRepository([List<InventoryItem>? items])
    : _items = List.of(items ?? seedInventory());
  final List<InventoryItem> _items;
  var _nextId = 100;

  @override
  Future<List<InventoryItem>> all() async {
    await _wait();
    return List.of(_items);
  }

  @override
  Future<InventoryItem> save(InventoryItem item) async {
    await _wait();
    if (item.quantity < 0 || item.reorderLevel < 0) {
      throw ArgumentError('Stock cannot go below 0.');
    }
    final name = item.name.trim(), unit = item.unit.trim();
    if (name.isEmpty || unit.isEmpty) {
      throw ArgumentError('Name and unit are required.');
    }
    final saved = InventoryItem(
      itemId: item.itemId.isEmpty ? 'inv-${_nextId++}' : item.itemId,
      name: name,
      unit: unit,
      quantity: item.quantity,
      reorderLevel: item.reorderLevel,
    );
    if (item.itemId.isEmpty) {
      _items.add(saved);
      return saved;
    }
    final i = _items.indexWhere((x) => x.itemId == item.itemId);
    if (i < 0) throw StateError('Item not found.');
    return _items[i] = saved;
  }

  @override
  Future<void> deductUsage(String serviceId) async {
    await _wait();
    for (final u in seedUsage) {
      if (u.serviceId != serviceId) continue;
      final i = _items.indexWhere((x) => x.itemId == u.itemId);
      if (i < 0) continue; // item deleted since; nothing to deduct
      final left = _items[i].quantity - u.quantityUsed;
      _items[i] = _items[i].copyWith(quantity: left < 0 ? 0 : left);
    }
  }

  @override
  Future<void> delete(String itemId) async {
    await _wait();
    final i = _items.indexWhere((x) => x.itemId == itemId);
    if (i < 0) throw StateError('Item not found.');
    _items.removeAt(i);
  }
}
