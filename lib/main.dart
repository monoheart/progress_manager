import 'package:flutter/material.dart';

import 'home_page.dart';

void main() {
  runApp(const ProgressManagerApp());
}

class ProgressManagerApp extends StatelessWidget {
  const ProgressManagerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '作品进度',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      home: const HomePage(),
    );
  }
}
