import 'package:flutter/material.dart';

import 'debug/ngenius_log.dart';
import 'models/ngenius_config.dart';
import 'models/ngenius_pay_request.dart';
import 'models/ngenius_payment_result.dart';
import 'order/ngenius_order_source.dart';
import 'sync/payment_result_sync.dart';
import 'ui/payment_sheet.dart';

/// Facade used by MagicClean to run a native N-Genius card payment.
class NgeniusPayment {
  NgeniusPayment._();

  static final NgeniusPayment instance = NgeniusPayment._();

  NgeniusConfig _config = NgeniusConfig.fromEnvironment();
  NgeniusOrderSource? _orderSource;
  PaymentResultSync _sync = const NoOpPaymentResultSync();

  /// Call once at app start (optional if dart-defines are set).
  void configure({
    NgeniusConfig? config,
    NgeniusOrderSource? orderSource,
    PaymentResultSync? sync,
  }) {
    if (config != null) _config = config;
    if (orderSource != null) _orderSource = orderSource;
    if (sync != null) _sync = sync;
  }

  NgeniusConfig get config => _config;

  NgeniusOrderSource get _source =>
      _orderSource ?? DirectNgeniusOrderSource(_config);

  /// Creates the gateway order, then opens the themed payment bottom sheet.
  Future<NgeniusPaymentResult> pay(
    NgeniusPayRequest request, {
    required BuildContext context,
  }) async {
    ngeniusLog.i(
      'pay start amount=${request.amount} ${request.currencyCode} '
      'ref=${request.merchantOrderReference}',
    );
    try {
      final order = await _source.resolve(request);
      if (!context.mounted) {
        ngeniusLog.w('pay cancelled because the screen was closed');
        return NgeniusPaymentResult.cancelled();
      }

      final result = await showNgeniusPaymentSheet(
        context: context,
        order: order,
        amount: request.amount,
        currencyCode: request.currencyCode,
        displayName: request.displayName,
        applePayMerchantId: _config.applePayMerchantId,
      );

      ngeniusLog.i(
        'pay finished status=${result.status.name} '
        'ref=${result.orderReference ?? result.transactionId}',
      );
      await _sync.sync(
        merchantOrderReference: request.merchantOrderReference,
        resultJson: result.toJson(),
      );

      return result;
    } catch (e, stack) {
      ngeniusLog.e('pay failed', error: e, stackTrace: stack);
      final failed = NgeniusPaymentResult.failed(e.toString());
      if (context.mounted) {
        await showNgeniusOutcomeSheet(context: context, result: failed);
      }
      return failed;
    }
  }
}
