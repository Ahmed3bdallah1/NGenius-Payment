import 'package:flutter/material.dart';
import 'package:ngenius_payment/ngenius_payment.dart';

void main() {
  NgeniusPayment.instance.configure(
    config: NgeniusConfig.fromEnvironment(region: NgeniusRegion.ksa),
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Text('ngenius_payment example — use Magic Clean app to pay'),
        ),
      ),
    );
  }
}
