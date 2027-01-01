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

  test('AD-11 zero-write check catches direct, chained, and aliased Firestore writes', () {
    expect(
      _findDirectFirestoreWrite('''
import 'package:cloud_firestore/cloud_firestore.dart';
void write(FirebaseFirestore db) {
  final doc = db.collection('tickets').doc('t1');
  doc.set({'a': 1});
}
'''),
      isNotNull,
    );
    expect(
      _findDirectFirestoreWrite('''
import 'package:cloud_firestore/cloud_firestore.dart';
void write(FirebaseFirestore db) {
  final CollectionReference<Map<String, dynamic>> tickets = db.collection('tickets');
  tickets.add({'a': 1});
}
'''),
      isNotNull,
    );
    expect(
      _findDirectFirestoreWrite('''
import 'package:cloud_firestore/cloud_firestore.dart';
class Writer {
  Writer(this._tickets);
  final CollectionReference<Map<String, dynamic>> _tickets;
  void write() {
    _tickets.add({'a': 1});
  }
}
'''),
      isNotNull,
    );
    expect(
      _findDirectFirestoreWrite('''
import 'package:cloud_firestore/cloud_firestore.dart';
void write(FirebaseFirestore db) {
  late CollectionReference<Object?>? items = db.collection('tickets');
  items?.add({'a': 1});
}
'''),
      isNotNull,
    );
    expect(
      _findDirectFirestoreWrite('''
import 'package:cloud_firestore/cloud_firestore.dart';
void write(FirebaseFirestore db) {
  final tickets = db.collection('tickets');
  tickets.add({'a': 1});
}
'''),
      isNotNull,
    );
    expect(
      _findDirectFirestoreWrite('''
import 'package:cloud_firestore/cloud_firestore.dart';
void write(FirebaseFirestore db) {
  db.collection('tickets').add({'a': 1});
}
'''),
      isNotNull,
    );
    expect(
      _findDirectFirestoreWrite('''
import 'package:cloud_firestore/cloud_firestore.dart';
void write(FirebaseFirestore db) {
  final ref = db.collection('tickets').doc('t1');
  ref.update({'status': 'canceled'});
}
'''),
      isNotNull,
    );
    expect(
      _findDirectFirestoreWrite('''
import 'package:cloud_firestore/cloud_firestore.dart';
void write(FirebaseFirestore db) {
  final ref = db.collection('tickets').doc('t1');
  ref.delete();
}
'''),
      isNotNull,
    );
    expect(
      _findDirectFirestoreWrite('''
void write(dynamic db) {
  db.batch();
}
'''),
      isNotNull,
    );
    expect(
      _findDirectFirestoreWrite('''
void write(dynamic db) {
  db.runTransaction((tx) async => null);
}
'''),
      isNotNull,
    );
    expect(
      _findDirectFirestoreWrite('''
import 'package:cloud_firestore/cloud_firestore.dart';
void write() {
  // doc.set({'comment': true});
  final controller = StreamController<int>();
  controller.add(1);
}
'''),
      isNull,
    );
  });

  test('client code performs zero direct Cloud Firestore writes (AD-01)', () {
    final dartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    for (final file in dartFiles) {
      final violation = _findDirectFirestoreWrite(file.readAsStringSync());
      expect(
        violation,
        isNull,
        reason:
            '${file.path} must not perform direct Firestore writes (AD-01): $violation',
      );
    }
  });
}

String _stripCommentsAndStrings(String source) {
  final out = StringBuffer();
  var i = 0;
  while (i < source.length) {
    final c = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (c == '/' && next == '/') {
      while (i < source.length && source[i] != '\n') {
        i++;
      }
      continue;
    }
    if (c == '/' && next == '*') {
      i += 2;
      while (i + 1 < source.length &&
          !(source[i] == '*' && source[i + 1] == '/')) {
        i++;
      }
      i += 2;
      continue;
    }
    if (c == "'" || c == '"') {
      final quote = c;
      final triple =
          i + 2 < source.length &&
          source[i + 1] == quote &&
          source[i + 2] == quote;
      i += triple ? 3 : 1;
      while (i < source.length) {
        if (source[i] == '\\') {
          i += 2;
          continue;
        }
        if (triple &&
            i + 2 < source.length &&
            source[i] == quote &&
            source[i + 1] == quote &&
            source[i + 2] == quote) {
          i += 3;
          break;
        }
        if (!triple && source[i] == quote) {
          i++;
          break;
        }
        i++;
      }
      out.write('""');
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

String? _findDirectFirestoreWrite(String rawSource) {
  final importsFirestore = RegExp(
    r'''(?:import|export)\s+['"]package:cloud_firestore/''',
  ).hasMatch(rawSource);
  final code = _stripCommentsAndStrings(rawSource);

  final batchOrTx = RegExp(r'\.(?:batch|runTransaction)\s*\(').firstMatch(code);
  if (batchOrTx != null) {
    return 'forbidden Firestore call "${batchOrTx.group(0)}"';
  }

  final chainedWrite = RegExp(
    r'\.(?:collection|collectionGroup|doc)\s*\([\s\S]*?\)\s*\.(?:set|update|delete|add|batch|runTransaction)\s*\(',
  ).firstMatch(code);
  if (chainedWrite != null) {
    return 'forbidden chained Firestore write "${chainedWrite.group(0)}"';
  }

  if (!importsFirestore) return null;

  final writeType = RegExp(r'\b(?:WriteBatch|SetOptions|FieldValue)\b')
      .firstMatch(code);
  if (writeType != null) {
    return 'forbidden Firestore write API "${writeType.group(0)}"';
  }

  final directMutator = RegExp(r'\.(?:set|update|delete)\s*\(')
      .firstMatch(code);
  if (directMutator != null) {
    return 'forbidden Firestore write method "${directMutator.group(0)}"';
  }

  final refVars = <String>{
    ...RegExp(
      r'\b(?:late\s+)?(?:final\s+|var\s+)?(?:[A-Za-z_]\w*(?:<(?:[^<>]|<[^<>]*>)*>)?\??\s+)?([A-Za-z_]\w*)\s*=[^;]*\.(?:collection|collectionGroup|doc)\s*\(',
    ).allMatches(code).map((m) => m.group(1)!),
    ...RegExp(
      r'\b(?:CollectionReference|DocumentReference)(?:<(?:[^<>]|<[^<>]*>)*>)?\??\s+([A-Za-z_]\w*)\b',
    ).allMatches(code).map((m) => m.group(1)!),
  };
  for (final name in refVars) {
    if (RegExp('\\b${RegExp.escape(name)}(?:\\s*[!?])?\\s*\\.add\\s*\\(')
        .hasMatch(code)) {
      return 'forbidden Firestore .add() on reference "$name"';
    }
  }

  return null;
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
  // Debug-only composition root wires fake repository overrides without
  // exporting fake implementations from production feature barrels.
  if (path.startsWith('lib/dev/') &&
      RegExp(r'^package:dawr/features/[^/]+/data/fake_[^/]+_repository\.dart$')
          .hasMatch(uri)) {
    return true;
  }
  return uri == 'package:dawr/features/$target/$target.dart';
}
