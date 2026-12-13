import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('ngenius_payment');

/// iOS PassKit bridge. Returns null when the payer cancels the Apple sheet.
class NgeniusApplePay {
  const NgeniusApplePay._();

  static bool get isIos => defaultTargetPlatform == TargetPlatform.iOS;

  static Future<bool> isAvailable() async {
    if (!isIos) return false;
    try {
      final available = await _channel.invokeMethod<bool>('isApplePayAvailable');
      return available == true;
    } on PlatformException {
      return false;
    }
  }

  /// The Apple Pay `paymentData` object, or null if the payer cancelled.
  static Future<Map<String, dynamic>?> authorize({
    required String merchantId,
    required double amount,
    required String currencyCode,
    required String label,
  }) async {
    final response = await _channel.invokeMethod<dynamic>('authorizeApplePay', {
      'merchantId': merchantId,
      'amount': amount.toStringAsFixed(2),
      'currencyCode': currencyCode,
      'label': label,
    });
    if (response is! Map) return null;
    final payload = Map<String, dynamic>.from(response);
    if (payload['cancelled'] == true) return null;
    final paymentData = payload['paymentData'];
    if (paymentData is! Map) return null;
    return _jsonMap(paymentData);
  }

  static Map<String, dynamic> _jsonMap(Map<dynamic, dynamic> source) {
    return source.map((key, value) => MapEntry('$key', _jsonValue(value)));
  }

  static Object? _jsonValue(Object? value) {
    if (value is Map) return _jsonMap(value);
    if (value is List) return value.map(_jsonValue).toList();
    return value;
  }
}

/// Official PassKit button. Taps are delivered through [onPressed].
class NgeniusApplePayButton extends StatefulWidget {
  final VoidCallback? onPressed;

  const NgeniusApplePayButton({super.key, this.onPressed});

  @override
  State<NgeniusApplePayButton> createState() => _NgeniusApplePayButtonState();
}

class _NgeniusApplePayButtonState extends State<NgeniusApplePayButton> {
  MethodChannel? _viewChannel;

  @override
  void dispose() {
    _viewChannel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: UiKitView(
          viewType: 'ngenius_apple_pay_button',
          gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
            Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
          },
          onPlatformViewCreated: (id) {
            final channel = MethodChannel('ngenius_apple_pay_button_$id');
            _viewChannel = channel;
            channel.setMethodCallHandler((call) async {
              if (call.method == 'pressed') widget.onPressed?.call();
            });
          },
        ),
      ),
    );
  }
}
