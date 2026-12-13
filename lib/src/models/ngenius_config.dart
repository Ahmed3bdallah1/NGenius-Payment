/// Gateway region / environment used to build identity & order URLs.
enum NgeniusRegion { uae, ksa }

enum NgeniusEnvironment { sandbox, uat, prod }

/// Sandbox/production credentials for direct N-Genius API calls.
///
/// Prefer `--dart-define` or [NgeniusPayment.configure]. Do **not** ship
/// production API keys in the app binary long-term — move order creation
/// to your backend and pass [authUrl]/[payPageUrl] instead.
class NgeniusConfig {
  final NgeniusEnvironment environment;
  final NgeniusRegion region;
  final String apiKey;
  final String outletReference;
  final String realm;
  final String? redirectUrl;

  /// Apple Merchant ID from the Apple Developer portal. Must match
  /// `com.apple.developer.in-app-payments` in the iOS entitlements.
  /// Empty hides the Apple Pay button.
  final String applePayMerchantId;

  const NgeniusConfig({
    this.environment = NgeniusEnvironment.sandbox,
    this.region = NgeniusRegion.ksa,
    required this.apiKey,
    required this.outletReference,
    required this.realm,
    this.redirectUrl,
    this.applePayMerchantId = '',
  });

  /// Reads keys from compile-time defines:
  /// `--dart-define=NGENIUS_API_KEY=...`
  /// `--dart-define=NGENIUS_OUTLET=...`
  /// `--dart-define=NGENIUS_REALM=...`
  factory NgeniusConfig.fromEnvironment({
    NgeniusEnvironment environment = NgeniusEnvironment.sandbox,
    NgeniusRegion region = NgeniusRegion.ksa,
  }) {
    return NgeniusConfig(
      environment: environment,
      region: region,
      apiKey: const String.fromEnvironment('NGENIUS_API_KEY'),
      outletReference: const String.fromEnvironment('NGENIUS_OUTLET'),
      realm: const String.fromEnvironment('NGENIUS_REALM'),
      applePayMerchantId:
          const String.fromEnvironment('NGENIUS_APPLE_PAY_MERCHANT_ID'),
    );
  }

  bool get isConfigured =>
      apiKey.isNotEmpty && outletReference.isNotEmpty && realm.isNotEmpty;

  String get identityUrl {
    final base = _gatewayHost;
    return '$base/identity/auth/access-token';
  }

  String get ordersUrl {
    final base = _gatewayHost;
    return '$base/transactions/outlets/$outletReference/orders';
  }

  String get recurringOrdersUrl {
    final base = _gatewayHost;
    return '$base/recurring-payment/outlets/$outletReference/orders';
  }

  String orderUrl(String orderReference) => '$ordersUrl/$orderReference';

  String get _gatewayHost {
    if (region == NgeniusRegion.uae) {
      switch (environment) {
        case NgeniusEnvironment.sandbox:
        case NgeniusEnvironment.uat:
          return 'https://api-gateway-uat.ngenius-payments.com';
        case NgeniusEnvironment.prod:
          return 'https://api-gateway.ngenius-payments.com';
      }
    }
    switch (environment) {
      case NgeniusEnvironment.sandbox:
      case NgeniusEnvironment.uat:
        return 'https://api-gateway.sandbox.ksa.ngenius-payments.com';
      case NgeniusEnvironment.prod:
        return 'https://api-gateway.ksa.ngenius-payments.com';
    }
  }
}
