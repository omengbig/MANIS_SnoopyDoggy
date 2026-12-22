/// A row of `public.customers`, with its `customer_profiles` row if any.
class Customer {
  const Customer({
    required this.customerId,
    required this.whatsappPhone,
    required this.name,
    this.profile = const CustomerProfile(),
  });

  final String customerId, whatsappPhone, name;
  final CustomerProfile profile;

  /// On-device cache format (NFR-SUS-03), not the API's.
  Map<String, Object?> toJson() => {
    'customer_id': customerId,
    'whatsapp_phone': whatsappPhone,
    'name': name,
    'allergy_alert': profile.allergyAlert,
    'preferred_nail_shape': profile.preferredNailShape,
    'treatment_notes': profile.treatmentNotes,
  };

  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
    customerId: j['customer_id'] as String,
    whatsappPhone: j['whatsapp_phone'] as String,
    name: j['name'] as String,
    profile: CustomerProfile(
      allergyAlert: j['allergy_alert'] as String?,
      preferredNailShape: j['preferred_nail_shape'] as String?,
      treatmentNotes: j['treatment_notes'] as String?,
    ),
  );
}

class CustomerProfile {
  const CustomerProfile({
    this.allergyAlert,
    this.preferredNailShape,
    this.treatmentNotes,
  }) : loadFailed = false;

  /// The profile exists or not, we couldn't tell. Never show this as "nothing
  /// recorded", save it, or cache it: the customer may have an allergy (D11).
  const CustomerProfile.unavailable()
    : allergyAlert = null,
      preferredNailShape = null,
      treatmentNotes = null,
      loadFailed = true;

  final String? allergyAlert, preferredNailShape, treatmentNotes;
  final bool loadFailed;
}
