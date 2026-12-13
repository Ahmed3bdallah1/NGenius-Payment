import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../apple/apple_pay.dart';
import '../card/card_gateway.dart';
import '../models/ngenius_payment_result.dart';
import '../order/ngenius_order_source.dart';

Future<NgeniusPaymentResult> showNgeniusPaymentSheet({
  required BuildContext context,
  required CreatedNgeniusOrder order,
  required double amount,
  required String currencyCode,
  required String displayName,
  required String applePayMerchantId,
}) {
  return showModalBottomSheet<NgeniusPaymentResult>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) =>
        _PaymentSheet(
          order: order,
          amount: amount,
          currencyCode: currencyCode,
          displayName: displayName,
          applePayMerchantId: applePayMerchantId,
        ),
  ).then((result) async {
    final payment = result ?? NgeniusPaymentResult.cancelled();
    debugPrint('Ngenius payment result: ${payment.toJson()}');
    if (!context.mounted) return payment;
    if (payment.isCancelled) {
      final arabic = Localizations.localeOf(context).languageCode == 'ar';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            arabic ? 'تم إلغاء عملية الدفع' : 'Payment was cancelled',
          ),
        ),
      );
      return payment;
    }
    await showNgeniusOutcomeSheet(
      context: context,
      result: payment,
      amount: payment.amount ?? amount,
      currencyCode: payment.currency ?? currencyCode,
    );
    return payment;
  });
}

Future<void> showNgeniusOutcomeSheet({
  required BuildContext context,
  required NgeniusPaymentResult result,
  double? amount,
  String? currencyCode,
}) {
  final arabic = Localizations.localeOf(context).languageCode == 'ar';
  final success = result.isSuccess;
  final message = _outcomeMessage(result, arabic);
  final reference = result.transactionId ?? result.orderReference;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final primary = theme.colorScheme.primary;
      return Directionality(
        textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Icon(
                    success
                        ? Icons.check_circle_rounded
                        : Icons.error_rounded,
                    size: 64,
                    color: success ? const Color(0xff1B8A4A) : theme.colorScheme.error,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    success
                        ? (arabic ? 'تمت العملية بنجاح' : 'Transaction succeeded')
                        : (arabic ? 'فشلت العملية' : 'Transaction failed'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (success && amount != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      '${amount.toStringAsFixed(2)} ${currencyCode ?? ''}'.trim(),
                      style: TextStyle(
                        color: primary,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ],
                  if (!success && message.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: theme.colorScheme.error,
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (reference != null && reference.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      arabic ? 'رقم العملية: $reference' : 'Reference: $reference',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: Text(
                        arabic ? 'تم' : 'Done',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

String _outcomeMessage(NgeniusPaymentResult result, bool arabic) {
  final raw = result.rawMessage?.replaceFirst('Bad state: ', '').trim();
  if (raw != null && raw.isNotEmpty) return raw;
  if (result.isSuccess) return '';
  return arabic ? 'لم تكتمل عملية الدفع' : 'Payment was not completed';
}

class _PaymentSheet extends StatefulWidget {
  final CreatedNgeniusOrder order;
  final double amount;
  final String currencyCode;
  final String displayName;
  final String applePayMerchantId;

  const _PaymentSheet({
    required this.order,
    required this.amount,
    required this.currencyCode,
    required this.displayName,
    required this.applePayMerchantId,
  });

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  final _gateway = NgeniusCardGateway();
  final _number = TextEditingController();
  final _name = TextEditingController();
  final _expiry = TextEditingController();
  final _cvv = TextEditingController();
  final _numberFocus = FocusNode();
  final _nameFocus = FocusNode();
  final _cvvFocus = FocusNode();
  final _expiryFocus = FocusNode();

  bool _busy = false;
  bool _allowPop = false;
  bool _applePayAvailable = false;
  String? _error;
  ThreeDsChallenge? _challenge;
  WebViewController? _webView;

  bool get _arabic =>
      Localizations
          .localeOf(context)
          .languageCode == 'ar';

  String _t(String en, String ar) => _arabic ? ar : en;

  @override
  void initState() {
    super.initState();
    final merchantId = widget.applePayMerchantId.trim();
    _applePayAvailable = merchantId.isNotEmpty && NgeniusApplePay.isIos;
  }

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    _expiry.dispose();
    _cvv.dispose();
    _numberFocus.dispose();
    _nameFocus.dispose();
    _cvvFocus.dispose();
    _expiryFocus.dispose();
    super.dispose();
  }

  String get _pan => _number.text.replaceAll(RegExp(r'\D'), '');

  _CardBrand get _brand => _detectBrand(_pan);

  bool get _cardNumberComplete => _pan.length == 16;

  bool get _cardNumberInvalid => _cardNumberComplete && !_luhn(_pan);

  bool get _canPay =>
      !_busy &&
          _cardNumberComplete &&
          _luhn(_pan) &&
          _validExpiry(_expiry.text) &&
          _cvv.text
              .trim()
              .length >= 3 &&
          _name.text
              .trim()
              .length >= 2;

  void _close(NgeniusPaymentResult result) {
    if (!mounted || _allowPop) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(result);
    });
  }

  Future<void> _pay() async {
    if (!_canPay) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final outcome = await _gateway.charge(
        order: widget.order,
        pan: _pan,
        expiryYearMonth: _expiryToYearMonth(_expiry.text),
        cvv: _cvv.text.trim(),
        cardholderName: _name.text.trim(),
      );
      if (!mounted) return;
      if (outcome.challenge != null) {
        _openChallenge(outcome.challenge!);
        return;
      }
      _close(outcome.result ??
          NgeniusPaymentResult.failed('Payment was not completed'));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _safeMessage(error);
      });
    }
  }

  Future<void> _payWithApple() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final label = widget.displayName.trim().isEmpty
          ? 'Magic Clean'
          : widget.displayName.trim();
      final paymentData = await NgeniusApplePay.authorize(
        merchantId: widget.applePayMerchantId.trim(),
        amount: widget.amount,
        currencyCode: widget.currencyCode,
        label: label,
      );
      if (!mounted) return;
      if (paymentData == null) {
        setState(() => _busy = false);
        return;
      }
      final outcome = await _gateway.chargeApplePay(
        order: widget.order,
        paymentData: paymentData,
      );
      if (!mounted) return;
      if (outcome.challenge != null) {
        _openChallenge(outcome.challenge!);
        return;
      }
      _close(outcome.result ??
          NgeniusPaymentResult.failed('Payment was not completed'));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _safeMessage(error);
      });
    }
  }

  void _openChallenge(ThreeDsChallenge challenge) {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (_isComplete(request.url, challenge)) {
              _completeChallenge(challenge);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (url) {
            if (_isComplete(url, challenge)) {
              _completeChallenge(challenge);
            }
          },
        ),
      )
      ..loadHtmlString(challenge.html);
    setState(() {
      _challenge = challenge;
      _webView = controller;
      _busy = false;
    });
  }

  bool _isComplete(String url, ThreeDsChallenge challenge) {
    return challenge.completionUrls.any(
          (prefix) => prefix.isNotEmpty && url.startsWith(prefix),
    );
  }

  Future<void> _completeChallenge(ThreeDsChallenge challenge) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await _gateway.finishChallenge(challenge);
      if (!mounted) return;
      _close(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _challenge = null;
        _webView = null;
        _error = _safeMessage(error);
      });
    }
  }

  String _safeMessage(Object error) {
    final text = error.toString().replaceFirst('Bad state: ', '');
    if (text.toLowerCase().contains('pan') || text.contains(_pan)) {
      return _t('Payment failed', 'فشل الدفع');
    }
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onPrimary = theme.colorScheme.onPrimary;
    final surface = theme.colorScheme.surface;

    return PopScope(
      canPop: _allowPop,
      child: Directionality(
        textDirection: _arabic ? TextDirection.rtl : TextDirection.ltr,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery
                .viewInsetsOf(context)
                .bottom,
          ),
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery
                  .sizeOf(context)
                  .height * 0.92,
            ),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28)),
            ),
            child: SafeArea(
              top: false,
              child: _challenge != null && _webView != null
                  ? _challengeBody(primary)
                  : _formBody(theme, primary, onPrimary),
            ),
          ),
        ),
      ),
    );
  }

  Widget _challengeBody(Color primary) {
    return Column(
      children: [
        _header(primary),
        Expanded(
          child: Stack(
            children: [
              WebViewWidget(controller: _webView!),
              if (_busy) const Center(child: CircularProgressIndicator()),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _poweredBy(),
        ),
      ],
    );
  }

  Widget _formBody(ThemeData theme, Color primary, Color onPrimary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          _header(primary),
          Text(
            _t('Payment details', 'تفاصيل الدفع'),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${widget.amount.toStringAsFixed(2)} ${widget.currencyCode}',
            textAlign: TextAlign.center,
            style: TextStyle(color: primary, fontWeight: FontWeight.w700),
          ),
          if (widget.displayName
              .trim()
              .isNotEmpty)
            Text(
              widget.displayName,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock_outline, size: 14, color: Colors.grey.shade600),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  _t(
                    'Your card details are encrypted and processed securely.',
                    'بيانات بطاقتك مشفّرة وتتم معالجتها بأمان.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (_applePayAvailable) ...[
            AbsorbPointer(
              absorbing: _busy,
              child: NgeniusApplePayButton(onPressed: _payWithApple),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: Divider(color: Colors.grey.shade300)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    _t('or pay by card', 'أو ادفع بالبطاقة'),
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                ),
                Expanded(child: Divider(color: Colors.grey.shade300)),
              ],
            ),
            const SizedBox(height: 16),
          ],
          Row(
            children: [
              _brandTile(_CardBrand.mastercard, primary),
              const SizedBox(width: 10),
              _brandTile(_CardBrand.visa, primary),
              const SizedBox(width: 10),
              _brandTile(_CardBrand.mada, primary),
            ],
          ),
          const SizedBox(height: 18),
          _label(_t('Card number', 'رقم البطاقة')),
          _field(
            controller: _number,
            focusNode: _numberFocus,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _nameFocus.requestFocus(),
            hint: '0000 0000 0000 0000',
            primary: primary,
            invalid: _cardNumberInvalid,
            keyboard: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(16),
              _CardNumberFormatter(),
            ],
            onChanged: (_) {
              if (_pan.length == 16 && _luhn(_pan)) {
                _nameFocus.requestFocus();
              }
            },
            trailing: _brand == _CardBrand.unknown
                ? null
                : _CardBrandLogo(brand: _brand, height: 14),
          ),
          if (_cardNumberInvalid) ...[
            const SizedBox(height: 6),
            Text(
              _t('Card number is not valid', 'رقم البطاقة غير صحيح'),
              textAlign: TextAlign.start,
              style: TextStyle(
                color: theme.colorScheme.error,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 14),
          _label(_t('Cardholder name', 'اسم حامل البطاقة')),
          _field(
            controller: _name,
            focusNode: _nameFocus,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _cvvFocus.requestFocus(),
            hint: 'FULL NAME',
            primary: primary,
            textCapitalization: TextCapitalization.characters,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _label(_t('Security code', 'رمز التحقق'))),
              const SizedBox(width: 12),
              Expanded(
                child: _label(_t('Expiry (MM/YY)', 'تاريخ الانتهاء (شهر/سنة)')),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: _field(
                  controller: _cvv,
                  focusNode: _cvvFocus,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _expiryFocus.requestFocus(),
                  hint: '•••',
                  primary: primary,
                  keyboard: TextInputType.number,
                  obscure: true,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  onChanged: (value) {
                    if (value.trim().length >= 3) {
                      _expiryFocus.requestFocus();
                    }
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _field(
                  controller: _expiry,
                  focusNode: _expiryFocus,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _expiryFocus.unfocus(),
                  hint: 'MM/YY',
                  primary: primary,
                  keyboard: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                    _ExpiryFormatter(),
                  ],
                  onChanged: (value) {
                    if (value.trim().length == 5) {
                      _expiryFocus.unfocus();
                    }
                  },
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: _canPay ? _pay : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: onPrimary,
                disabledBackgroundColor: primary.withValues(alpha: 0.35),
                disabledForegroundColor: onPrimary.withValues(alpha: 0.8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: _busy
                  ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: onPrimary,
                ),
              )
                  : Text(
                _t('Pay now', 'أدفع الآن'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _poweredBy(),
        ],
      ),
    );
  }

  Widget _poweredBy() {
    return Text(
      'Powered by N-Genius',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Colors.grey.shade500,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
      ),
    );
  }

  Widget _header(Color primary) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: IconButton(
        onPressed: _busy
            ? null
            : () => _close(NgeniusPaymentResult.cancelled()),
        icon: Icon(Icons.close, color: primary),
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        textAlign: TextAlign.start,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required Color primary,
    FocusNode? focusNode,
    TextInputAction? textInputAction,
    ValueChanged<String>? onSubmitted,
    ValueChanged<String>? onChanged,
    TextInputType? keyboard,
    List<TextInputFormatter>? inputFormatters,
    bool obscure = false,
    bool invalid = false,
    bool digits = true,
    TextCapitalization textCapitalization = TextCapitalization.none,
    Widget? trailing,
  }) {
    final markOnStart = Directionality.of(context) == TextDirection.rtl;
    final Widget? mark = trailing == null
        ? null
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: trailing,
          );
    const markConstraints = BoxConstraints(
      minWidth: 32,
      maxWidth: 40,
      minHeight: 16,
      maxHeight: 20,
    );

    return TextField(
      controller: controller,
      focusNode: focusNode,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      keyboardType: keyboard,
      obscureText: obscure,
      textCapitalization: textCapitalization,
      inputFormatters: inputFormatters,
      onChanged: (value) {
        setState(() {});
        onChanged?.call(value);
      },
      textDirection: digits ? TextDirection.ltr : null,
      textAlign: digits ? TextAlign.left : TextAlign.start,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: markOnStart ? mark : null,
        suffixIcon: markOnStart ? null : mark,
        prefixIconConstraints:
            markOnStart && mark != null ? markConstraints : null,
        suffixIconConstraints:
            !markOnStart && mark != null ? markConstraints : null,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
            horizontal: 14, vertical: 16),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: invalid
                ? Theme
                .of(context)
                .colorScheme
                .error
                : Colors.grey.shade300,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: invalid ? Theme
                .of(context)
                .colorScheme
                .error : primary,
            width: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _brandTile(_CardBrand brand, Color primary) {
    final selected = _brand == brand && _pan.isNotEmpty;
    return Expanded(
      child: Container(
        height: 54,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? primary : Colors.grey.shade300,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: _CardBrandLogo(brand: brand, height: 22),
      ),
    );
  }
}

class _CardBrandLogo extends StatelessWidget {
  final _CardBrand brand;
  final double height;

  const _CardBrandLogo({required this.brand, required this.height});

  @override
  Widget build(BuildContext context) {
    return switch (brand) {
      _CardBrand.mastercard => _MastercardLogo(height: height),
      _CardBrand.visa => _VisaLogo(height: height),
      _CardBrand.mada => _MadaLogo(height: height),
      _CardBrand.unknown => const SizedBox.shrink(),
    };
  }
}

class _MastercardLogo extends StatelessWidget {
  final double height;

  const _MastercardLogo({required this.height});

  @override
  Widget build(BuildContext context) {
    final size = height * 1.7;
    return SizedBox(
      width: size,
      height: height,
      child: CustomPaint(painter: _MastercardPainter()),
    );
  }
}

class _MastercardPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.height / 2;
    final left = Offset(size.width * 0.34, size.height / 2);
    final right = Offset(size.width * 0.66, size.height / 2);
    canvas.drawCircle(left, radius, Paint()
      ..color = const Color(0xFFEB001B));
    canvas.drawCircle(right, radius, Paint()
      ..color = const Color(0xFFF79E1B));
    canvas.save();
    canvas.clipPath(
      Path()
        ..addOval(Rect.fromCircle(center: left, radius: radius)),
    );
    canvas.drawCircle(right, radius, Paint()
      ..color = const Color(0xFFFF5F00));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _VisaLogo extends StatelessWidget {
  final double height;

  const _VisaLogo({required this.height});

  @override
  Widget build(BuildContext context) {
    return Text(
      'VISA',
      style: TextStyle(
        color: const Color(0xFF1A1F71),
        fontSize: height * 0.95,
        fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic,
        letterSpacing: 0.6,
        height: 1,
      ),
    );
  }
}

class _MadaLogo extends StatelessWidget {
  final double height;

  const _MadaLogo({required this.height});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: height * 0.28,
          height: height,
          decoration: BoxDecoration(
            color: const Color(0xFF84C441),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        SizedBox(width: height * 0.12),
        Container(
          width: height * 0.28,
          height: height,
          decoration: BoxDecoration(
            color: const Color(0xFF00A3E0),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        SizedBox(width: height * 0.18),
        Text(
          'mada',
          style: TextStyle(
            color: const Color(0xFF1B3A4B),
            fontSize: height * 0.85,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
      ],
    );
  }
}

enum _CardBrand { visa, mastercard, mada, unknown }

_CardBrand _detectBrand(String pan) {
  const mada = [
    '588845',
    '440647',
    '440795',
    '446404',
    '457865',
    '968201',
    '968202',
    '968203',
    '968204',
    '968205',
    '636120',
    '417633',
    '468540',
    '524130',
    '521076',
    '558563',
    '446393',
  ];
  for (final prefix in mada) {
    if (pan.startsWith(prefix)) return _CardBrand.mada;
  }
  if (pan.startsWith('4')) return _CardBrand.visa;
  if (RegExp(r'^(5[1-5]|2[2-7])').hasMatch(pan)) return _CardBrand.mastercard;
  return _CardBrand.unknown;
}

bool _luhn(String pan) {
  if (pan.length < 13) return false;
  var sum = 0;
  var alternate = false;
  for (var i = pan.length - 1; i >= 0; i--) {
    var digit = int.tryParse(pan[i]);
    if (digit == null) return false;
    if (alternate) {
      digit *= 2;
      if (digit > 9) digit -= 9;
    }
    sum += digit;
    alternate = !alternate;
  }
  return sum % 10 == 0;
}

bool _validExpiry(String value) {
  final match = RegExp(r'^(\d{2})/(\d{2})$').firstMatch(value.trim());
  if (match == null) return false;
  final month = int.parse(match.group(1)!);
  final year = 2000 + int.parse(match.group(2)!);
  if (month < 1 || month > 12) return false;
  final now = DateTime.now();
  final expiry = DateTime(year, month + 1);
  return expiry.isAfter(DateTime(now.year, now.month));
}

String _expiryToYearMonth(String value) {
  final parts = value.split('/');
  final month = parts[0];
  final year = '20${parts[1]}';
  return '$year-$month';
}

class _CardNumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue,
      TextEditingValue newValue,) {
    final digits = newValue.text.replaceAll(' ', '');
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i != 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(digits[i]);
    }
    final text = buffer.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _ExpiryFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue,
      TextEditingValue newValue,) {
    final digits = newValue.text.replaceAll('/', '');
    final text = digits.length <= 2
        ? digits
        : '${digits.substring(0, 2)}/${digits.substring(2)}';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
