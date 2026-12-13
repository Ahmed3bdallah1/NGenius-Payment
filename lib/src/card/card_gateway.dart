import 'dart:convert';
import 'dart:io';

import '../debug/ngenius_log.dart';
import '../models/ngenius_payment_result.dart';
import '../order/ngenius_order_source.dart';

class ThreeDsChallenge {
  final String html;
  final String bearerToken;
  final String paymentSelfUrl;
  final String? challengeResponseUrl;
  final List<String> completionUrls;

  const ThreeDsChallenge({
    required this.html,
    required this.bearerToken,
    required this.paymentSelfUrl,
    required this.completionUrls,
    this.challengeResponseUrl,
  });
}

class _GatewaySession {
  final String paymentToken;
  final String accessToken;

  const _GatewaySession({
    required this.paymentToken,
    required this.accessToken,
  });

  Map<String, String> get paymentHeaders => {
        'Accept': 'application/vnd.ni-payment.v2+json',
        'Content-Type': 'application/vnd.ni-payment.v2+json',
        'Authorization': 'Bearer $paymentToken',
      };
}

class CardChargeOutcome {
  final NgeniusPaymentResult? result;
  final ThreeDsChallenge? challenge;

  const CardChargeOutcome._({this.result, this.challenge});

  factory CardChargeOutcome.done(NgeniusPaymentResult result) =>
      CardChargeOutcome._(result: result);

  factory CardChargeOutcome.needsChallenge(ThreeDsChallenge challenge) =>
      CardChargeOutcome._(challenge: challenge);
}

/// Talks to the same N-Genius card endpoints the native SDK uses.
class NgeniusCardGateway {
  Future<CardChargeOutcome> charge({
    required CreatedNgeniusOrder order,
    required String pan,
    required String expiryYearMonth,
    required String cvv,
    required String cardholderName,
  }) async {
    ngeniusLog.i(
      'charge start order=${order.orderReference} '
      'panLen=${pan.length} expiry=$expiryYearMonth '
      'cvvLen=${cvv.length} nameLen=${cardholderName.trim().length}',
    );
    final opened = await _authorize(order);
    final session = opened.session;
    final linked = await _paymentLink(
      order: order,
      session: session,
      authorized: opened.authorized,
      linkName: 'payment:card',
      missingMessage: 'Card payment link is missing',
    );
    final paymentUrl = linked.url;
    final self = linked.self;
    ngeniusLog.d('card link ${_safeUrl(paymentUrl)}');

    final payerIp = await _requesterIp(order.payPageUrl);
    if (payerIp == null) {
      ngeniusLog.w('payer IP is empty; the gateway rejects the card without it');
    }
    final paid = await _send(
      method: 'PUT',
      url: paymentUrl,
      headers: session.paymentHeaders,
      body: jsonEncode({
        'pan': pan,
        'expiry': expiryYearMonth,
        'cvv': cvv,
        'cardholderName': cardholderName,
        if (payerIp != null) 'payerIp': payerIp,
      }),
    );

    ngeniusLog.i('card response state=${paid.json['state']}');
    final outcome = _outcome(
      json: paid.json,
      bearerToken: session.paymentToken,
      paymentSelfUrl: self,
    );
    if (outcome.challenge == null && stateIsAwaiting(paid.json)) {
      ngeniusLog.i('starting 3DS2 authentication');
      return _start3ds2(
        paid.json,
        bearerToken: session.paymentToken,
        paymentSelfUrl: self,
        browserIp: payerIp,
        notificationUrl: _notificationUrl(order),
      );
    }
    return outcome;
  }

  /// Sends an Apple Pay `paymentData` object on the same payment session.
  Future<CardChargeOutcome> chargeApplePay({
    required CreatedNgeniusOrder order,
    required Map<String, dynamic> paymentData,
  }) async {
    ngeniusLog.i('apple pay start order=${order.orderReference}');
    final opened = await _authorize(order);
    final session = opened.session;
    final linked = await _paymentLink(
      order: order,
      session: session,
      authorized: opened.authorized,
      linkName: 'payment:apple_pay',
      missingMessage: 'Apple Pay is not enabled for this merchant',
    );
    ngeniusLog.d('apple pay link ${_safeUrl(linked.url)}');
    final paid = await _send(
      method: 'PUT',
      url: linked.url,
      headers: session.paymentHeaders,
      body: jsonEncode(paymentData),
    );
    ngeniusLog.i('apple pay response state=${paid.json['state']}');
    final outcome = _outcome(
      json: paid.json,
      bearerToken: session.paymentToken,
      paymentSelfUrl: linked.self,
    );
    if (outcome.challenge == null && stateIsAwaiting(paid.json)) {
      ngeniusLog.i('starting 3DS2 authentication');
      return _start3ds2(
        paid.json,
        bearerToken: session.paymentToken,
        paymentSelfUrl: linked.self,
        browserIp: await _requesterIp(order.payPageUrl),
        notificationUrl: _notificationUrl(order),
      );
    }
    return outcome;
  }

  Future<({_GatewaySession session, Map<String, dynamic> authorized})>
      _authorize(CreatedNgeniusOrder order) async {
    final code = _codeFromPayPage(order.payPageUrl);
    ngeniusLog.d('authorizing payment session ${_safeUrl(order.authUrl)}');
    final authorized = await _send(
      method: 'POST',
      url: order.authUrl,
      headers: const {
        'Accept': 'application/vnd.ni-payment.v2+json',
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: 'code=${Uri.encodeQueryComponent(code)}',
    );
    final session = _sessionFrom(authorized.headers);
    if (session == null) {
      ngeniusLog.e('payment session cookies were missing');
      throw StateError('Payment session was not created');
    }
    ngeniusLog.d(
      'payment session ready '
      'paymentTokenLen=${session.paymentToken.length} '
      'accessTokenLen=${session.accessToken.length}',
    );
    return (session: session, authorized: authorized.json);
  }

  Future<({String url, String self})> _paymentLink({
    required CreatedNgeniusOrder order,
    required _GatewaySession session,
    required Map<String, dynamic> authorized,
    required String linkName,
    required String missingMessage,
  }) async {
    final created = _decodeJson(order.orderJson);
    var url = _href(created, [
      '_embedded',
      'payment',
      0,
      '_links',
      linkName,
      'href',
    ]);
    var selfUrl = _href(created, [
      '_embedded',
      'payment',
      0,
      '_links',
      'self',
      'href',
    ]);
    if (url == null || url.isEmpty) {
      ngeniusLog.d('$linkName missing on created order, loading cnp:order');
      final orderUrl = _href(authorized, ['_links', 'cnp:order', 'href']);
      if (orderUrl == null || orderUrl.isEmpty) {
        throw StateError(missingMessage);
      }
      final orderResponse = await _send(
        method: 'GET',
        url: orderUrl,
        headers: {
          'Accept': 'application/vnd.ni-payment.v2+json',
          'Authorization': 'Bearer ${session.accessToken}',
        },
      );
      url = _href(orderResponse.json, [
        '_embedded',
        'payment',
        0,
        '_links',
        linkName,
        'href',
      ]);
      selfUrl = _href(orderResponse.json, [
        '_embedded',
        'payment',
        0,
        '_links',
        'self',
        'href',
      ]);
    }
    if (url == null || url.isEmpty) {
      ngeniusLog.e('$linkName payment link is missing');
      throw StateError(missingMessage);
    }
    return (url: url, self: selfUrl ?? url);
  }

  Future<CardChargeOutcome> _start3ds2(
    Map<String, dynamic> json, {
    required String bearerToken,
    required String paymentSelfUrl,
    String? browserIp,
    String? notificationUrl,
  }) async {
    final authUrl = _href(json, ['_links', 'cnp:3ds2-authentication', 'href']);
    if (authUrl == null || authUrl.isEmpty) {
      ngeniusLog.e('3DS2 authentication link is missing');
      return CardChargeOutcome.done(
        NgeniusPaymentResult.failed('Bank verification is unavailable'),
      );
    }
    final callback = (notificationUrl != null && notificationUrl.isNotEmpty)
        ? notificationUrl
        : _href(json, ['_links', 'cnp:3ds2-challenge-response', 'href']);
    if (browserIp == null || browserIp.isEmpty) {
      ngeniusLog.w('3DS2 browserIp is empty');
    }
    ngeniusLog.d('3DS2 notification ${_safeUrl(callback ?? authUrl)}');
    final authenticated = await _send(
      method: 'POST',
      url: authUrl,
      headers: {
        'Accept': 'application/vnd.ni-payment.v2+json',
        'Content-Type': 'application/vnd.ni-payment.v2+json',
        'Authorization': 'Bearer $bearerToken',
      },
      body: jsonEncode({
        'deviceChannel': 'BRW',
        'threeDSCompInd': 'Y',
        'notificationURL': callback ?? authUrl,
        'browserInfo': {
          'browserAcceptHeader':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'browserJavaEnabled': true,
          'browserJavascriptEnabled': true,
          'browserLanguage': 'ar-SA',
          'browserTZ': '-180',
          'browserUserAgent':
              'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
          'browserColorDepth': '24',
          'browserScreenHeight': '800',
          'browserScreenWidth': '400',
          if (browserIp != null && browserIp.isNotEmpty) 'browserIP': browserIp,
          'challengeWindowSize': '05',
        },
      }),
    );
    ngeniusLog.i(
      '3DS2 auth state=${authenticated.json['state']} '
      '${_outcomeDetail(authenticated.json) ?? ''}'.trim(),
    );
    return _outcome(
      json: authenticated.json,
      bearerToken: bearerToken,
      paymentSelfUrl: paymentSelfUrl,
      notificationUrl: callback,
    );
  }

  Future<NgeniusPaymentResult> finishChallenge(ThreeDsChallenge challenge) async {
    ngeniusLog.i('finishing 3DS challenge');
    if (challenge.challengeResponseUrl != null &&
        challenge.challengeResponseUrl!.isNotEmpty) {
      final posted = await _send(
        method: 'POST',
        url: challenge.challengeResponseUrl!,
        headers: {
          'Accept': 'application/vnd.ni-payment.v2+json',
          'Content-Type': 'application/vnd.ni-payment.v2+json',
          'Authorization': 'Bearer ${challenge.bearerToken}',
        },
        body: '{}',
      );
      final direct = _statusFromState(posted.json['state'] as String?);
      if (direct != null && direct != NgeniusPaymentStatus.unknown) {
        return _resultFor(direct, posted.json);
      }
    }

    final payment = await _send(
      method: 'GET',
      url: challenge.paymentSelfUrl,
      headers: {
        'Accept': 'application/vnd.ni-payment.v2+json',
        'Authorization': 'Bearer ${challenge.bearerToken}',
      },
    );
    final status =
        _statusFromState(payment.json['state'] as String?) ??
        NgeniusPaymentStatus.failed;
    return _resultFor(status, payment.json);
  }

  CardChargeOutcome _outcome({
    required Map<String, dynamic> json,
    required String bearerToken,
    required String paymentSelfUrl,
    String? notificationUrl,
  }) {
    final state = json['state'] as String? ?? '';
    final status = _statusFromState(state);
    if (status != null && state.toUpperCase() != 'AWAIT_3DS') {
      final detail = _outcomeDetail(json);
      if (detail != null) ngeniusLog.w('payment $state — $detail');
      return CardChargeOutcome.done(_resultFor(status, json));
    }

    final challenge = _challengeFrom(
      json,
      bearerToken: bearerToken,
      paymentSelfUrl: paymentSelfUrl,
      notificationUrl: notificationUrl,
    );
    if (challenge != null) {
      ngeniusLog.i('3DS challenge required');
      return CardChargeOutcome.needsChallenge(challenge);
    }
    return CardChargeOutcome.done(
      NgeniusPaymentResult.failed(
        (json['message'] as String?) ?? 'Payment was not completed',
      ),
    );
  }

  ThreeDsChallenge? _challengeFrom(
    Map<String, dynamic> json, {
    required String bearerToken,
    required String paymentSelfUrl,
    String? notificationUrl,
  }) {
    final links = json['_links'];
    final threeDs = json['3ds'];
    final threeDs2 = json['3ds2'];
    final gatewayUrl = _href(json, ['_links', 'cnp:3ds', 'href']) ?? '';
    final challengeResponseUrl = _href(json, [
      '_links',
      'cnp:3ds2-challenge-response',
      'href',
    ]);

    if (threeDs is Map) {
      final acsUrl = threeDs['acsUrl'] as String? ?? '';
      final paReq = threeDs['acsPaReq'] as String? ?? '';
      final md = threeDs['acsMd'] as String? ?? '';
      if (acsUrl.isNotEmpty && paReq.isNotEmpty) {
        return ThreeDsChallenge(
          html: _autoPostForm(acsUrl, {
            'PaReq': paReq,
            'MD': md,
            'TermUrl': gatewayUrl,
          }),
          bearerToken: bearerToken,
          paymentSelfUrl: paymentSelfUrl,
          challengeResponseUrl: challengeResponseUrl,
          completionUrls: [
            if (gatewayUrl.isNotEmpty) gatewayUrl,
            if (challengeResponseUrl != null) challengeResponseUrl,
            if (notificationUrl != null) notificationUrl,
          ],
        );
      }
    }

    if (threeDs2 is Map) {
      final acsUrl =
          (threeDs2['acsURL'] ?? threeDs2['acsUrl']) as String? ?? '';
      final creq =
          (threeDs2['base64EncodedCReq'] ?? threeDs2['creq']) as String? ??
          '';
      if (acsUrl.isNotEmpty && creq.isNotEmpty) {
        return ThreeDsChallenge(
          html: _autoPostForm(acsUrl, {'creq': creq}),
          bearerToken: bearerToken,
          paymentSelfUrl: paymentSelfUrl,
          challengeResponseUrl: challengeResponseUrl,
          completionUrls: [
            if (challengeResponseUrl != null) challengeResponseUrl,
            if (gatewayUrl.isNotEmpty) gatewayUrl,
            if (notificationUrl != null) notificationUrl,
          ],
        );
      }
    }

    if (links is Map && stateIsAwaiting(json)) {
      return null;
    }
    return null;
  }

  bool stateIsAwaiting(Map<String, dynamic> json) =>
      (json['state'] as String?)?.toUpperCase() == 'AWAIT_3DS';

  String? _notificationUrl(CreatedNgeniusOrder order) {
    final attributes = _decodeJson(order.orderJson)['merchantAttributes'];
    if (attributes is Map) {
      final redirect = attributes['redirectUrl']?.toString().trim();
      if (redirect != null && redirect.startsWith('https://')) return redirect;
    }
    return null;
  }

  String? _outcomeDetail(Map<String, dynamic> json) {
    final parts = <String>[];
    final threeDs = json['3ds2'];
    if (threeDs is Map) {
      final status = threeDs['transStatus']?.toString().trim();
      final reason = threeDs['transStatusReason']?.toString().trim();
      final summary = (threeDs['summaryText'] ?? threeDs['summary'])
          ?.toString()
          .trim();
      if (status != null && status.isNotEmpty) parts.add('3DS $status');
      if (reason != null && reason.isNotEmpty) parts.add(reason);
      if (summary != null && summary.isNotEmpty) parts.add(summary);
    }
    final auth = json['authResponse'];
    if (auth is Map) {
      final message = auth['resultMessage']?.toString().trim();
      final code = auth['resultCode']?.toString().trim();
      if (message != null && message.isNotEmpty) {
        parts.add(message);
      } else if (code != null && code.isNotEmpty) {
        parts.add(code);
      }
    }
    if (parts.isEmpty) return null;
    return parts.join(' — ');
  }

  NgeniusPaymentResult _resultFor(
    NgeniusPaymentStatus status,
    Map<String, dynamic> json,
  ) {
    return NgeniusPaymentResult(
      status: status,
      transactionId: json['reference'] as String?,
      orderReference: json['orderReference'] as String?,
      rawMessage: _outcomeDetail(json) ??
          json['message'] as String? ??
          json['state'] as String?,
      paidAt: status == NgeniusPaymentStatus.success ||
              status == NgeniusPaymentStatus.authorised
          ? DateTime.now()
          : null,
    );
  }

  NgeniusPaymentStatus? _statusFromState(String? state) {
    switch (state?.toUpperCase()) {
      case 'PURCHASED':
      case 'CAPTURED':
        return NgeniusPaymentStatus.success;
      case 'AUTHORISED':
      case 'AUTHORIZED':
        return NgeniusPaymentStatus.authorised;
      case 'FAILED':
        return NgeniusPaymentStatus.failed;
      case 'POST_AUTH_REVIEW':
        return NgeniusPaymentStatus.postAuthReview;
      case 'PARTIALLY_AUTHORISED':
      case 'PARTIALLY_AUTHORIZED':
        return NgeniusPaymentStatus.partiallyAuthorised;
      case 'AWAIT_3DS':
        return NgeniusPaymentStatus.unknown;
      default:
        return null;
    }
  }

  String _autoPostForm(String action, Map<String, String> fields) {
    final inputs = fields.entries
        .map(
          (entry) =>
              '<input type="hidden" name="${_escape(entry.key)}" value="${_escape(entry.value)}">',
        )
        .join();
    return '''
<!DOCTYPE html>
<html><body onload="document.forms[0].submit()">
<form method="POST" action="${_escape(action)}">$inputs</form>
</body></html>
''';
  }

  String _escape(String value) => const HtmlEscape().convert(value);

  String? _href(Map<String, dynamic> json, List<Object> path) {
    Object? current = json;
    for (final part in path) {
      if (part is int) {
        if (current is! List || part >= current.length) return null;
        current = current[part];
      } else {
        if (current is! Map) return null;
        current = current[part];
      }
    }
    return current as String?;
  }

  String _codeFromPayPage(String payPageUrl) {
    final code = Uri.tryParse(payPageUrl)?.queryParameters['code'];
    if (code != null && code.isNotEmpty) return code;
    final raw = payPageUrl.split('code=').last.split('&').first;
    if (raw.isEmpty) {
      throw StateError('Payment code is missing');
    }
    return raw;
  }

  _GatewaySession? _sessionFrom(Map<String, List<String>> headers) {
    final cookies = headers['set-cookie'] ?? const <String>[];
    String? paymentToken;
    String? accessToken;
    for (final cookie in cookies) {
      for (final part in cookie.split(RegExp(r'[;,\n]'))) {
        final trimmed = part.trim();
        if (trimmed.startsWith('payment-token=')) {
          paymentToken = trimmed.substring('payment-token='.length);
        } else if (trimmed.startsWith('access-token=')) {
          accessToken = trimmed.substring('access-token='.length);
        }
      }
    }
    if (paymentToken == null || paymentToken.isEmpty) return null;
    return _GatewaySession(
      paymentToken: paymentToken,
      accessToken: accessToken == null || accessToken.isEmpty
          ? paymentToken
          : accessToken,
    );
  }

  Map<String, dynamic> _decodeJson(String raw) {
    if (raw.trim().isEmpty) return const {};
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    return const {};
  }

  Future<String?> _requesterIp(String payPageUrl) async {
    final host = Uri.tryParse(payPageUrl)?.host;
    if (host == null || host.isEmpty) {
      ngeniusLog.w('payer IP skipped: pay page host is missing');
      return null;
    }
    final url = 'https://$host/api/requester-ip';
    ngeniusLog.d('payer IP lookup $url');
    try {
      final response = await _send(method: 'GET', url: url);
      final ip = _readIp(response.json);
      if (ip != null) {
        ngeniusLog.i('payer IP resolved from pay page');
        return ip;
      }
      ngeniusLog.w('payer IP response had no address: ${response.json.keys.toList()}');
    } catch (error, stack) {
      ngeniusLog.w('payer IP lookup failed', error: error, stackTrace: stack);
    }
    return _publicIpFallback();
  }

  Future<String?> _publicIpFallback() async {
    const url = 'https://api.ipify.org?format=json';
    ngeniusLog.d('payer IP fallback $url');
    try {
      final response = await _send(method: 'GET', url: url);
      final ip = _readIp(response.json);
      if (ip != null) {
        ngeniusLog.i('payer IP resolved from fallback');
        return ip;
      }
    } catch (error, stack) {
      ngeniusLog.w('payer IP fallback failed', error: error, stackTrace: stack);
    }
    return null;
  }

  String? _readIp(Map<String, dynamic> json) {
    for (final key in ['requesterIp', 'payerIp', 'payer_ip', 'ip']) {
      final value = json[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  String _failureMessage(int status, Map<String, dynamic> json) {
    final errors = json['errors'];
    if (errors is List) {
      final lines = <String>[];
      for (final error in errors) {
        if (error is! Map) continue;
        final location = error['location']?.toString().trim();
        final code = error['errorCode']?.toString().trim();
        final raw = (error['localizedMessage'] ?? error['message'])
            ?.toString()
            .trim();
        final friendly = _friendlyGatewayMessage(raw, code);
        if (location != null && location.isNotEmpty) {
          lines.add('$location: $friendly');
        } else if (friendly.isNotEmpty) {
          lines.add(friendly);
        }
      }
      if (lines.isNotEmpty) return lines.join('\n');
    }
    final message = json['message']?.toString().trim();
    if (message != null && message.isNotEmpty && !message.startsWith('{')) {
      return message;
    }
    return 'Payment request failed ($status)';
  }

  String _friendlyGatewayMessage(String? message, String? code) {
    final raw = message ?? '';
    if (raw.contains('emptyField') || code == 'emptyField') {
      return 'must not be empty';
    }
    if (raw.isNotEmpty && !raw.startsWith('{')) return raw;
    if (code != null && code.isNotEmpty) return code;
    return raw;
  }

  String _safeUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    return uri.replace(queryParameters: const {}).toString();
  }

  Future<({Map<String, List<String>> headers, Map<String, dynamic> json})>
  _send({
    required String method,
    required String url,
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final client = HttpClient();
    try {
      final request = await client.openUrl(method, Uri.parse(url));
      headers.forEach((name, value) {
        if (name.toLowerCase() == 'content-type') {
          final parts = value.split('/');
          if (parts.length == 2) {
            request.headers.contentType = ContentType(parts[0], parts[1]);
            return;
          }
        }
        request.headers.set(name, value);
      });
      if (body != null) {
        final bytes = utf8.encode(body);
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final headerMap = <String, List<String>>{};
      response.headers.forEach((name, values) {
        headerMap[name.toLowerCase()] = values;
      });
      Map<String, dynamic> json = const {};
      if (text.isNotEmpty) {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) json = decoded;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = _failureMessage(response.statusCode, json);
        ngeniusLog.e(
          '$method ${_safeUrl(url)} -> ${response.statusCode} $message',
        );
        throw StateError(message);
      }
      ngeniusLog.d('$method ${_safeUrl(url)} -> ${response.statusCode}');
      return (headers: headerMap, json: json);
    } finally {
      client.close(force: true);
    }
  }
}
