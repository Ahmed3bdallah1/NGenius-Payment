/// Hook for posting payment results to your MagicClean backend later.
abstract class PaymentResultSync {
  Future<void> sync({
    required String? merchantOrderReference,
    required Map<String, dynamic> resultJson,
  });
}

/// No-op implementation used until the backend payment-confirm endpoint exists.
class NoOpPaymentResultSync implements PaymentResultSync {
  const NoOpPaymentResultSync();

  @override
  Future<void> sync({
    required String? merchantOrderReference,
    required Map<String, dynamic> resultJson,
  }) async {}
}
