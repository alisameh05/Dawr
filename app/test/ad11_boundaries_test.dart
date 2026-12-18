import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const features = <String>[
    'auth',
    'organization',
    'queue_ops',
    'customer_ticket',
    'analytics',
    'reviews',
    'settings',
  ];

  final importPattern = RegExp(
    r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
    multiLine: true,
  );

  test('AD-11 feature-first directory structure and public barrels exist', () {
    expect(Directory('lib/core').existsSync(), isTrue);
    expect(File('lib/core/core.dart').existsSync(), isTrue);

    for (final feature in features) {
      expect(
        File('lib/features/$feature/$feature.dart').existsSync(),
        isTrue,
        reason: 'Missing public export barrel for feature $feature',
      );
      for (final layer in const <String>['data', 'domain', 'presentation']) {
        expect(
          Directory('lib/features/$feature/$layer').existsSync(),
          isTrue,
          reason: 'Missing $layer directory for feature $feature',
        );
      }
    }
  });

  test('domain layers do not import Flutter UI or Firebase SDKs', () {
    final dartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));

    for (final file in dartFiles) {
      final normalized = file.path.replaceAll('\\', '/');
      final isDomainFile = normalized.contains('/domain/');
      if (!isDomainFile) continue;

      final content = file.readAsStringSync();
      for (final match in importPattern.allMatches(content)) {
        final uri = match.group(1)!;
        expect(
          uri.startsWith('package:flutter/'),
          isFalse,
          reason: '$normalized must not import Flutter UI ($uri)',
        );
        expect(
          uri.startsWith('package:firebase_') ||
              uri.startsWith('package:cloud_firestore'),
          isFalse,
          reason: '$normalized must not import Firebase SDKs ($uri)',
        );
      }
    }
  });

  test('features do not import private layers of other features or relative escapes', () {
    final privateFeatureImport = RegExp(
      r'^package:dawr/features/([^/]+)/(?:data|domain|presentation)/',
    );

    final dartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));

    for (final file in dartFiles) {
      final normalized = file.path.replaceAll('\\', '/');
      final content = file.readAsStringSync();

      for (final match in importPattern.allMatches(content)) {
        final uri = match.group(1)!;
        expect(
          uri.startsWith('.'),
          isFalse,
          reason:
              '$normalized must use package:dawr/... imports instead of relative "$uri"',
        );

        final featurePrefixMatch = RegExp(r'lib/features/([^/]+)/')
            .firstMatch(normalized);
        if (featurePrefixMatch != null) {
          final currentFeature = featurePrefixMatch.group(1)!;
          final targetMatch = privateFeatureImport.firstMatch(uri);
          if (targetMatch != null) {
            final targetFeature = targetMatch.group(1)!;
            expect(
              targetFeature,
              equals(currentFeature),
              reason:
                  '$normalized must import package:dawr/features/$targetFeature/$targetFeature.dart instead of private layer "$uri"',
            );
          }
        }
      }
    }
  });
}
