import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';

/// Root widget for the DAWR mobile application.
class DawrApp extends StatelessWidget {
  const DawrApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: AppIdentity.englishName,
      debugShowCheckedModeBanner: false,
      home: LaunchScreen(),
    );
  }
}
