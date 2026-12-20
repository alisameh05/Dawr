import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final bootstrapContainer = ProviderContainer();
  final buildInformation = await bootstrapContainer
      .read(buildInformationReaderProvider)
      .read();
  bootstrapContainer.dispose();
  runApp(
    ProviderScope(
      overrides: [buildInformationProvider.overrideWithValue(buildInformation)],
      child: const DawrApp(),
    ),
  );
}
