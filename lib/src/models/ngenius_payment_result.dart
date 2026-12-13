enum NgeniusPaymentStatus {
  success,
  authorised,
  cancelled,
  failed,
  postAuthReview,
  partiallyAuthorised,
  unknown,
}

class NgeniusPaymentResult {
  final NgeniusPaymentStatus status;
  final String? transactionId;
  final String? orderReference;
  final String? name;
  final double? amount;
  final String? currency;
  final DateTime? paidAt;
  final String? rawMessage;

  const NgeniusPaymentResult({
    required this.status,
    this.transactionId,
    this.orderReference,
    this.name,
    this.amount,
    this.currency,
    this.paidAt,
    this.rawMessage,
  });

  bool get isSuccess =>
      status == NgeniusPaymentStatus.success ||
      status == NgeniusPaymentStatus.authorised;

  bool get isCancelled => status == NgeniusPaymentStatus.cancelled;

  Map<String, dynamic> toJson() => {
        'status': status.name,
        'transaction_id': transactionId,
        'order_reference': orderReference,
        'name': name,
        'amount': amount,
        'currency': currency,
        'paid_at': paidAt?.toIso8601String(),
        'raw_message': rawMessage,
      };

  factory NgeniusPaymentResult.fromNativeMap(
    Map<Object?, Object?> map, {
    String? name,
    double? amount,
    String? currency,
    String? orderReference,
  }) {
    final statusStr = (map['status'] as String?)?.toLowerCase() ?? 'unknown';
    final status = switch (statusStr) {
      'success' || 'captured' || 'purchased' => NgeniusPaymentStatus.success,
      'authorised' || 'authorized' => NgeniusPaymentStatus.authorised,
      'cancelled' || 'canceled' => NgeniusPaymentStatus.cancelled,
      'failed' => NgeniusPaymentStatus.failed,
      'post_auth_review' => NgeniusPaymentStatus.postAuthReview,
      'partially_authorised' ||
      'partially_authorized' =>
        NgeniusPaymentStatus.partiallyAuthorised,
      _ => NgeniusPaymentStatus.unknown,
    };

    DateTime? paidAt;
    final paidAtRaw = map['paidAt'] as String?;
    if (paidAtRaw != null && paidAtRaw.isNotEmpty) {
      paidAt = DateTime.tryParse(paidAtRaw);
    } else if (status == NgeniusPaymentStatus.success ||
        status == NgeniusPaymentStatus.authorised) {
      paidAt = DateTime.now();
    }

    return NgeniusPaymentResult(
      status: status,
      transactionId: map['transactionId'] as String? ??
          map['transaction_id'] as String?,
      orderReference: map['orderReference'] as String? ??
          map['order_reference'] as String? ??
          orderReference,
      name: map['name'] as String? ?? name,
      amount: (map['amount'] as num?)?.toDouble() ?? amount,
      currency: map['currency'] as String? ?? currency,
      paidAt: paidAt,
      rawMessage: map['message'] as String? ?? map['rawMessage'] as String?,
    );
  }

  factory NgeniusPaymentResult.failed(String message) => NgeniusPaymentResult(
        status: NgeniusPaymentStatus.failed,
        rawMessage: message,
        paidAt: null,
      );

  factory NgeniusPaymentResult.cancelled() => const NgeniusPaymentResult(
        status: NgeniusPaymentStatus.cancelled,
      );
}
