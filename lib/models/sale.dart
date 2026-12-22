import 'enums.dart';
import 'service.dart';

/// A row of `public.sales`: the payment for one completed appointment.
class Sale {
  const Sale({
    required this.saleId,
    required this.appointmentId,
    required this.serviceId,
    required this.amountRm,
    required this.paymentMethod,
    required this.paidAt,
    this.imageUrl,
    this.gelPolishUsed,
    this.colourCode,
    this.addOn,
  });

  final String saleId, appointmentId;

  /// The appointment's service, falling back to `sales.service_type` (a
  /// service uuid despite its name). Null when neither resolves.
  final String? serviceId;
  final double amountRm;
  final PaymentMethod? paymentMethod;

  /// UTC.
  final DateTime paidAt;

  /// The nail result photo: `designs.image_url` of the design whose
  /// `sale_id` is this sale. Not a `sales` column.
  final String? imageUrl;

  /// What was used, from the same design row.
  final String? gelPolishUsed, colourCode, addOn;

  Sale withDesign(Design design) => Sale(
    saleId: saleId,
    appointmentId: appointmentId,
    serviceId: serviceId,
    amountRm: amountRm,
    paymentMethod: paymentMethod,
    paidAt: paidAt,
    imageUrl: design.imageUrl,
    gelPolishUsed: design.gelPolishUsed,
    colourCode: design.colourCode,
    addOn: design.addOn,
  );

  Map<String, Object?> toJson() => {
    'saleId': saleId,
    'appointmentId': appointmentId,
    'serviceId': serviceId,
    'amountRm': amountRm,
    'paymentMethod': paymentMethod?.name,
    'paidAt': paidAt.toUtc().toIso8601String(),
    'imageUrl': imageUrl,
    'gelPolishUsed': gelPolishUsed,
    'colourCode': colourCode,
    'addOn': addOn,
  };

  factory Sale.fromJson(Map<String, dynamic> j) => Sale(
    saleId: j['saleId'] as String,
    appointmentId: j['appointmentId'] as String,
    serviceId: j['serviceId'] as String?,
    amountRm: (j['amountRm'] as num).toDouble(),
    paymentMethod: PaymentMethod.values
        .where((m) => m.name == j['paymentMethod'])
        .firstOrNull,
    paidAt: DateTime.parse(j['paidAt'] as String),
    imageUrl: j['imageUrl'] as String?,
    gelPolishUsed: j['gelPolishUsed'] as String?,
    colourCode: j['colourCode'] as String?,
    addOn: j['addOn'] as String?,
  );
}

/// A row of `public.service_item_usage`: stock one visit of a service uses
/// (FR-07).
class ServiceItemUsage {
  const ServiceItemUsage({
    required this.serviceId,
    required this.itemId,
    required this.quantityUsed,
  });

  final String serviceId, itemId;
  final int quantityUsed;
}
