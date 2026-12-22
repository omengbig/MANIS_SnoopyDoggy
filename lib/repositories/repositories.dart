import '../models/appointment.dart';
import '../models/customer.dart';
import '../models/customer_message.dart';
import '../models/enums.dart';
import '../models/inventory_item.dart';
import '../models/sale.dart';
import '../models/service.dart';

enum AuthFailureKind {
  invalidCredentials,
  connection,
  emailTaken,
  weakPassword,
}

class AuthFailure implements Exception {
  const AuthFailure(this.kind);
  final AuthFailureKind kind;
}

abstract interface class AuthRepository {
  bool get isSignedIn;

  /// Throws [AuthFailure].
  Future<void> signIn(String email, String password);

  /// Creates an owner account (Figma UI-01 Create account). Returns true when
  /// a session exists afterwards; false when email confirmation is pending.
  /// Throws [AuthFailure].
  Future<bool> signUp({
    required String name,
    required String email,
    required String password,
  });
  Future<void> signOut();
}

/// Queries are scoped to what a screen shows: never "every appointment ever",
/// which grows by ~1,800 rows a year at five bookings a day.
abstract interface class AppointmentRepository {
  /// Appointments starting on one Malaysia-time day (UI-02),
  /// e.g. `GET /appointments?date=2026-11-19`.
  Future<List<Appointment>> forDay(DateTime mytDay);

  /// Everything waiting for the owner (UI-03 and the tab badge): new booking
  /// requests (Pending) and customers' cancellation requests.
  Future<List<Appointment>> pending();

  /// One customer's appointments, newest first (UI-06).
  Future<List<Appointment>> forCustomer(String customerId);

  /// One appointment (UI-04). Throws [StateError] when it does not exist.
  Future<Appointment> byId(String appointmentId);

  /// Whether any appointment uses the service (BR-15).
  Future<bool> hasBookings(String serviceId);

  /// Applies BR-07 via [Appointment.moveTo]; throws [StateError] if not allowed.
  Future<Appointment> changeStatus(
    String appointmentId,
    AppointmentStatus next,
  );

  /// Creates a manual owner booking tagged with `booking_source = 'Manual Booking'`,
  /// enforcing BR-01 (daily cap) and BR-03 (no overlapping active bookings).
  Future<Appointment> createManualBooking({
    required String customerId,
    required String serviceId,
    required DateTime startAt,
    required DateTime endAt,
  });

  /// Confirms a customer's reschedule request via [Appointment.rescheduled]:
  /// the booking moves to the requested time. Throws [StateError] when there
  /// is no reschedule request.
  Future<Appointment> approveReschedule(String appointmentId);
}

/// The time a customer asked to reschedule to is no longer free (BR-03).
/// The request stays open so the owner can reject it instead.
class SlotTakenException implements Exception {
  const SlotTakenException();

  @override
  String toString() => 'That time is no longer free.';
}

abstract interface class CustomerRepository {
  /// Only the customers a screen shows, e.g. `GET /customers?ids=a,b`.
  /// Fetching by id (not caching the full list) also picks up customers the
  /// WhatsApp bot created since the last load.
  Future<List<Customer>> byIds(Set<String> customerIds);

  /// Every customer with their profile, by name (UI-06 list).
  Future<List<Customer>> all();

  /// Creates or replaces the customer's `customer_profiles` row.
  Future<void> saveProfile(String customerId, CustomerProfile profile);

  /// Updates `public.customers` (`name`, `whatsapp_phone`) and upserts
  /// `public.customer_profiles` (`preferred_nail_shape`, `allergy_alert`,
  /// `treatment_notes`). Throws [ArgumentError] if [Customer.name] is blank.
  Future<Customer> save(Customer customer);

  /// Deletes `public.customer_profiles`, detaches any historical
  /// `public.appointments` (`customer_id = null`), and deletes the
  /// `public.customers` row.
  Future<void> delete(String customerId);

  /// Finds an existing customer by WhatsApp phone or creates one.
  Future<Customer> findOrCreate({
    required String name,
    required String whatsappPhone,
  });
}

abstract interface class SalesRepository {
  /// Sales paid in one Malaysia-time month (UI-08). [mytMonth] is the 1st.
  Future<List<Sale>> forMonth(DateTime mytMonth);
  Future<List<Sale>> forCustomer(String customerId);

  /// Records the payment for a completed appointment (FR-12). The returned
  /// sale carries the id the database gave it.
  Future<Sale> record(Sale sale);
}

/// `public.customer_message_requests`: messages the WhatsApp bot sends to a
/// customer after the owner decides. The bot checks the table every 3 s.
abstract interface class CustomerMessageRepository {
  /// Queues [event] for the booking and returns the request id. If the same
  /// message is still queued (e.g. a second tap), returns that request.
  Future<String> request(String appointmentId, CustomerMessageEvent event);

  Future<MessageStatus> status(String requestId);
}

/// `public.designs`: nail result photos linked to a sale (FR-11).
abstract interface class DesignRepository {
  /// Designs by `sale_id`, for the sales that have one.
  Future<Map<String, Design>> designsForSales(Iterable<String> saleIds);

  /// Saves the photo of a completed visit. Private (`is_public = false`) so
  /// the WhatsApp bot doesn't show it to other customers.
  Future<Design> create(Design design);
}

abstract interface class ServiceRepository {
  Future<List<Service>> all();

  /// Adds when [Service.serviceId] is empty, otherwise updates.
  Future<Service> save(Service service);

  /// BR-15: returns false when the service has bookings and was only
  /// deactivated instead of deleted.
  Future<bool> delete(String serviceId);
}

abstract interface class InventoryRepository {
  Future<List<InventoryItem>> all();

  /// Adds the item when [InventoryItem.itemId] is empty, else updates it.
  /// Throws [ArgumentError] for negative quantity or reorder level (AC-07.3),
  /// or a new item without a name or unit.
  Future<InventoryItem> save(InventoryItem item);

  /// FR-07: subtracts the stock one visit of [serviceId] uses
  /// (`service_item_usage`), never below 0.
  Future<void> deductUsage(String serviceId);

  /// Permanently removes [itemId] from `inventory_items` (and any referencing
  /// `service_item_usage` rows). Throws [StateError] when the item is missing
  /// in mock storage.
  Future<void> delete(String itemId);
}
