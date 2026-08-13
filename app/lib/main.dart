import 'package:flutter/material.dart';

void main() => runApp(const OpencoderApp());

class OpencoderApp extends StatelessWidget {
  const OpencoderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OpenCoder',
      theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      home: const Scaffold(body: Center(child: Text('OpenCoder'))),
    );
  }
}
