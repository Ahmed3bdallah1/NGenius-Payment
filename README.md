# ngenius_payment

Flutter plugin that launches Network International (N-Genius) native card UI
on Android and iOS.

## Sandbox (current)

1. Configure credentials (do **not** use production keys in the app long-term):

```bash
flutter run \
  --dart-define=NGENIUS_API_KEY=YOUR_BASE64_API_KEY \
  --dart-define=NGENIUS_OUTLET=YOUR_OUTLET_REF \
  --dart-define=NGENIUS_REALM=YOUR_REALM
```

Or at runtime:

```dart
NgeniusPayment.instance.configure(
  config: NgeniusConfig(
    environment: NgeniusEnvironment.sandbox,
    region: NgeniusRegion.ksa,
    apiKey: '...',
    outletReference: '...',
    realm: '...',
  ),
);
```

2. Pay with items or a subscription label:

```dart
final result = await NgeniusPayment.instance.pay(
  NgeniusPayRequest(
    amount: 100.0,
    currencyCode: 'SAR',
    orderType: NgeniusOrderType.sale, // or recurring for packages
    items: [
      NgeniusLineItem(id: '1', name: 'Wash', amount: 100),
    ],
    merchantOrderReference: '42',
  ),
);

// result.status, result.transactionId, result.name, result.paidAt, ...
```

## Backend later

When your API creates the N-Genius order:

1. Return `authUrl`, `payPageUrl`, and ideally the raw `orderJson` (needed on iOS).
2. Call pay with those fields set — direct API key usage is skipped:

```dart
await NgeniusPayment.instance.pay(
  NgeniusPayRequest(
    amount: 100,
    authUrl: backend.authUrl,
    payPageUrl: backend.payPageUrl,
    orderJson: backend.orderJson,
    merchantOrderReference: '${backend.orderId}',
  ),
);
```

Or swap the source:

```dart
NgeniusPayment.instance.configure(
  orderSource: BackendNgeniusOrderSource(),
);
```

Implement [PaymentResultSync] and pass it to `configure(sync: ...)` to POST
`transaction_id` / `status` / `paid_at` to MagicClean when the endpoint exists.
The default is [NoOpPaymentResultSync].
