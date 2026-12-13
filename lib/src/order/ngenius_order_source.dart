import 'dart:convert';

import 'package:http/http.dart' as http;

import '../debug/ngenius_log.dart';
import '../models/ngenius_config.dart';
import '../models/ngenius_pay_request.dart';

class CreatedNgeniusOrder {
  final String orderReference;
  final String authUrl;
  final String payPageUrl;
  final String orderJson;
  final String? transactionId;

  const CreatedNgeniusOrder({
    required this.orderReference,
    required this.authUrl,
    required this.payPageUrl,
    required this.orderJson,
    this.transactionId,
  });
}

/// Creates (or accepts) gateway orders for the native SDK launch.
abstract class NgeniusOrderSource {
  Future<CreatedNgeniusOrder> resolve(NgeniusPayRequest request);
}

/// Direct sandbox/prod path: app holds API key and creates the N-Genius order.
class DirectNgeniusOrderSource implements NgeniusOrderSource {
  final NgeniusConfig config;
  final http.Client _client;

  DirectNgeniusOrderSource(this.config, {http.Client? client})
      : _client = client ?? http.Client();

  @override
  Future<CreatedNgeniusOrder> resolve(NgeniusPayRequest request) async {
    if (request.hasBackendOrder) {
      ngeniusLog.i(
        'using backend order ref=${request.merchantOrderReference}',
      );
      return CreatedNgeniusOrder(
        orderReference: request.merchantOrderReference ?? '',
        authUrl: request.authUrl!,
        payPageUrl: request.payPageUrl!,
        orderJson: request.orderJson ?? '{}',
      );
    }

    if (!config.isConfigured) {
      throw StateError(
        'NgeniusConfig is missing apiKey/outlet/realm. '
        'Pass --dart-define values or call NgeniusPayment.configure.',
      );
    }

    ngeniusLog.i(
      'creating order amount=${request.amount} ${request.currencyCode} '
      'ref=${request.merchantOrderReference} action=${request.action.name}',
    );
    final token = await _fetchAccessToken();
    final orderBody = await _createOrder(token, request);
    final created = _parseOrder(orderBody);
    ngeniusLog.i('order created ref=${created.orderReference}');
    return created;
  }

  Future<String> _fetchAccessToken() async {
    final response = await _client.post(
      Uri.parse(config.identityUrl),
      headers: {
        'Authorization': 'Basic ${config.apiKey}',
        'Content-Type': 'application/vnd.ni-identity.v1+json',
        'Accept': 'application/vnd.ni-identity.v1+json',
      },
      body: jsonEncode({'realmName': config.realm}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      ngeniusLog.e('access token failed (${response.statusCode})');
      throw StateError(
        'N-Genius access token failed (${response.statusCode}): ${response.body}',
      );
    }
    ngeniusLog.d('access token ready');

    final map = jsonDecode(response.body) as Map<String, dynamic>;
    final token = map['access_token'] as String?;
    if (token == null || token.isEmpty) {
      throw StateError('N-Genius access token missing in response');
    }
    return token;
  }

  Future<Map<String, dynamic>> _createOrder(
    String accessToken,
    NgeniusPayRequest request,
  ) async {
    final isRecurring = request.orderType == NgeniusOrderType.recurring;
    final url = isRecurring ? config.recurringOrdersUrl : config.ordersUrl;
    final contentType = isRecurring
        ? 'application/vnd.ni-recurring-payment.v2+json'
        : 'application/vnd.ni-payment.v2+json';

    final minorUnits = (request.amount * 100).round();
    final body = <String, dynamic>{
      'action': request.action == NgeniusAction.auth ? 'AUTH' : 'PURCHASE',
      'amount': {
        'currencyCode': request.currencyCode,
        'value': minorUnits,
      },
      'language': request.language,
      'description': request.description ?? request.displayName,
      'merchantAttributes': {
        if (request.merchantOrderReference != null)
          'merchantOrderReference': request.merchantOrderReference,
        'displayName': request.displayName,
        if (config.redirectUrl != null && config.redirectUrl!.trim().isNotEmpty)
          'redirectUrl': config.redirectUrl!.trim(),
      },
    };

    if (isRecurring) {
      body['type'] = 'RECURRING';
      body['frequency'] = 'MONTHLY';
      body['recurringDetails'] = {
        'recurringType': 'FIXED',
        'numberOfTenure': 12,
      };
    }

    final response = await _client.post(
      Uri.parse(url),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': contentType,
        'Accept': contentType,
      },
      body: jsonEncode(body),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      ngeniusLog.e(
        'create order failed (${response.statusCode}): ${response.body}',
      );
      throw StateError(
        'N-Genius create order failed (${response.statusCode}): ${response.body}',
      );
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  CreatedNgeniusOrder _parseOrder(Map<String, dynamic> order) {
    final reference = order['reference'] as String? ?? '';
    final links = order['_links'] as Map<String, dynamic>? ?? {};
    final authHref = _hrefOf(links['payment-authorization']) ??
        _hrefOf(links['payment:auth']);
    final payHref = _hrefOf(links['payment']);

    if (authHref == null || authHref.isEmpty) {
      throw StateError('N-Genius order missing payment-authorization link');
    }
    if (payHref == null || payHref.isEmpty) {
      throw StateError('N-Genius order missing payment link');
    }

    String? transactionId;
    final embedded = order['_embedded'] as Map<String, dynamic>?;
    final payments = embedded?['payment'];
    if (payments is List && payments.isNotEmpty) {
      final first = payments.first;
      if (first is Map<String, dynamic>) {
        transactionId = first['reference'] as String?;
      }
    }

    return CreatedNgeniusOrder(
      orderReference: reference,
      authUrl: authHref,
      payPageUrl: payHref,
      orderJson: jsonEncode(order),
      transactionId: transactionId,
    );
  }

  String? _hrefOf(dynamic link) {
    if (link is Map<String, dynamic>) {
      return link['href'] as String?;
    }
    return null;
  }
}

/// Backend-ready source: request must already contain authUrl + payPageUrl.
class BackendNgeniusOrderSource implements NgeniusOrderSource {
  @override
  Future<CreatedNgeniusOrder> resolve(NgeniusPayRequest request) async {
    if (!request.hasBackendOrder) {
      throw StateError(
        'BackendNgeniusOrderSource requires authUrl and payPageUrl on the request',
      );
    }
    return CreatedNgeniusOrder(
      orderReference: request.merchantOrderReference ?? '',
      authUrl: request.authUrl!,
      payPageUrl: request.payPageUrl!,
      orderJson: request.orderJson ?? '{}',
    );
  }
}
