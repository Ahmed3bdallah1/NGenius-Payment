import 'package:flutter_test/flutter_test.dart';
import 'package:ngenius_payment/ngenius_payment.dart';

void main() {
  test('NgeniusPayRequest displayName prefers subscription', () {
    const request = NgeniusPayRequest(
      amount: 10,
      subscriptionName: 'Gold',
      items: [NgeniusLineItem(id: '1', name: 'Item', amount: 10)],
    );
    expect(request.displayName, 'Gold');
  });

  test('hasBackendOrder requires both urls', () {
    const request = NgeniusPayRequest(
      amount: 1,
      authUrl: 'https://auth',
      payPageUrl: 'https://pay',
    );
    expect(request.hasBackendOrder, isTrue);
  });

  test('result maps success from native', () {
    final result = NgeniusPaymentResult.fromNativeMap(
      {'status': 'success', 'transactionId': 'tx-1'},
      name: 'Wash',
      amount: 50,
      currency: 'SAR',
      orderReference: 'ord-1',
    );
    expect(result.isSuccess, isTrue);
    expect(result.transactionId, 'tx-1');
    expect(result.name, 'Wash');
    expect(result.orderReference, 'ord-1');
    expect(result.paidAt, isNotNull);
  });
}
