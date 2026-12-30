import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final RegExp _directivePattern = RegExp(
  r'''(?:^\s*(?:import|export)\s+|\bif\s*\(\s*dart\.library\.[^)]+\)\s*)['"]([^'"]+)['"]''',
  multiLine: true,
);

List<({String path, String uri})> _collectDirectives() {
  final results = <({String path, String uri})>[];
  final dartFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'));

  for (final file in dartFiles) {
    final normalized = file.path.replaceAll('\\', '/');
    final content = file.readAsStringSync();
    for (final match in _directivePattern.allMatches(content)) {
      results.add((path: normalized, uri: match.group(1)!));
    }
  }
  return results;
}

void main() {
  test('AD-11 checks platform alternatives in imports and exports', () {
    const sample = """
import 'dart:async'
    if (dart.library.ui) 'package:flutter/material.dart';
export 'safe.dart' if (dart.library.io) 'package:dawr/core/data/fake.dart';
""";
    expect(_directivePattern.allMatches(sample).map((m) => m.group(1)), [
      'dart:async',
      'package:flutter/material.dart',
      'safe.dart',
      'package:dawr/core/data/fake.dart',
    ]);
  });

  test('AD-11 rejects private helpers and domain data dependencies', () {
    expect(
      _allowedLocalImport(
        'lib/features/auth/domain/user.dart',
        'package:dawr/core/data/backend.dart',
      ),
      isFalse,
    );
    expect(
      _allowedLocalImport(
        'lib/features/auth/domain/user.dart',
        'package:dawr/features/auth/data/profile.dart',
      ),
      isFalse,
    );
    expect(
      _allowedLocalImport(
        'lib/features/auth/presentation/home.dart',
        'package:dawr/features/settings/helper.dart',
      ),
      isFalse,
    );
    expect(
      _allowedLocalImport(
        'lib/features/auth/presentation/home.dart',
        'package:dawr/features/settings/settings.dart',
      ),
      isTrue,
    );
  });
  const features = <String>[
    'auth',
    'organization',
    'queue_ops',
    'customer_ticket',
    'analytics',
    'reviews',
    'settings',
  ];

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

  test('domain layers do not import Flutter UI, Firebase, or UI core', () {
    for (final entry in _collectDirectives()) {
      if (!entry.path.contains('/domain/')) continue;

      final uri = entry.uri;
      expect(
        uri.startsWith('package:flutter/') || uri == 'dart:ui',
        isFalse,
        reason: '${entry.path} must not import Flutter UI ($uri)',
      );
      expect(
        uri.startsWith('package:firebase_') ||
            uri.startsWith('package:cloud_firestore') ||
            uri.startsWith('package:cloud_functions'),
        isFalse,
        reason: '${entry.path} must not import Firebase SDKs ($uri)',
      );
      expect(
        uri == 'package:dawr/core/core.dart' ||
            uri.startsWith('package:dawr/core/presentation/') ||
            uri.startsWith('package:dawr/l10n/'),
        isFalse,
        reason:
            '${entry.path} must import pure Dart core/domain modules rather than Flutter-coupled $uri',
      );
    }
  });

  test('cross-module imports respect public barrels, core isolation, and package URIs', () {
    for (final entry in _collectDirectives()) {
      final uri = entry.uri;
      expect(
        uri.startsWith('.'),
        isFalse,
        reason:
            '${entry.path} must use package:dawr/... imports instead of relative "$uri"',
      );

      if (entry.path.startsWith('lib/core/')) {
        expect(
          uri.startsWith('package:dawr/features/'),
          isFalse,
          reason:
              '${entry.path} in core must not depend on feature module "$uri"',
        );
      }

      expect(
        _allowedLocalImport(entry.path, uri),
        isTrue,
        reason:
            '${entry.path} violates domain isolation or bypasses a public barrel via $uri',
      );
    }
  });

  test('client code performs zero direct Cloud Firestore writes (AD-01)', () {
    final writeCall = RegExp(
      r'\b(?:FirebaseFirestore|firestore|_firestore)\b[\s\S]{0,160}\.(?:set|update|delete|add|batch|runTransaction)\s*\(',
    );
    final dartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    for (final file in dartFiles) {
      final content = file.readAsStringSync();
      expect(
        writeCall.hasMatch(content),
        isFalse,
        reason: '${file.path} must not perform direct Firestore writes (AD-01)',
      );
    }
  });
}

bool _allowedLocalImport(String path, String uri) {
  if (!uri.startsWith('package:') && !uri.startsWith('dart:')) {
    return path.startsWith('lib/l10n/generated/');
  }
  if (!uri.startsWith('package:dawr/')) return true;
  if (path.contains('/domain/') && !uri.contains('/domain/')) return false;
  final target = RegExp(r'^package:dawr/features/([^/]+)/')
      .firstMatch(uri)
      ?.group(1);
  if (target == null || path.startsWith('lib/features/$target/')) return true;
  return uri == 'package:dawr/features/$target/$target.dart';
}
