enum NgeniusOrderType { sale, recurring }

enum NgeniusAction { purchase, auth }

class NgeniusLineItem {
  final String id;
  final String name;
  final int quantity;
  final double amount;

  const NgeniusLineItem({
    required this.id,
    required this.name,
    this.quantity = 1,
    required this.amount,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'quantity': quantity,
        'amount': amount,
      };
}

/// Input for [NgeniusPayment.pay].
///
/// Provide either:
/// - amount (+ config) so the plugin creates the gateway order directly, or
/// - [authUrl] + [payPageUrl] (and optionally [orderJson]) from your backend.
class NgeniusPayRequest {
  final double amount;
  final String currencyCode;
  final NgeniusAction action;
  final NgeniusOrderType orderType;
  final List<NgeniusLineItem> items;
  final String? subscriptionName;
  final String? merchantOrderReference;
  final String language;
  final String? description;

  /// When both are set, direct order creation is skipped (backend-ready path).
  final String? authUrl;
  final String? payPageUrl;

  /// Full create-order JSON (required on iOS when using backend path, or
  /// returned from direct create and forwarded to native).
  final String? orderJson;

  const NgeniusPayRequest({
    required this.amount,
    this.currencyCode = 'SAR',
    this.action = NgeniusAction.purchase,
    this.orderType = NgeniusOrderType.sale,
    this.items = const [],
    this.subscriptionName,
    this.merchantOrderReference,
    this.language = 'en',
    this.description,
    this.authUrl,
    this.payPageUrl,
    this.orderJson,
  });

  bool get hasBackendOrder =>
      authUrl != null &&
      authUrl!.isNotEmpty &&
      payPageUrl != null &&
      payPageUrl!.isNotEmpty;

  String get displayName {
    if (subscriptionName != null && subscriptionName!.trim().isNotEmpty) {
      return subscriptionName!.trim();
    }
    if (items.isNotEmpty) {
      return items.map((e) => e.name).where((n) => n.isNotEmpty).join(', ');
    }
    return description ?? 'Magic Clean';
  }

  NgeniusPayRequest copyWith({
    String? authUrl,
    String? payPageUrl,
    String? orderJson,
  }) {
    return NgeniusPayRequest(
      amount: amount,
      currencyCode: currencyCode,
      action: action,
      orderType: orderType,
      items: items,
      subscriptionName: subscriptionName,
      merchantOrderReference: merchantOrderReference,
      language: language,
      description: description,
      authUrl: authUrl ?? this.authUrl,
      payPageUrl: payPageUrl ?? this.payPageUrl,
      orderJson: orderJson ?? this.orderJson,
    );
  }
}
