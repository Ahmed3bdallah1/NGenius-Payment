import 'package:logger/logger.dart';

/// Debug log for the N-Genius plugin. Never pass card numbers, CVV, API keys,
/// or payment tokens into these messages.
final Logger ngeniusLog = Logger(
  printer: PrettyPrinter(
    methodCount: 0,
    errorMethodCount: 8,
    lineLength: 110,
    colors: false,
    printEmojis: false,
  ),
  level: Level.debug,
);
