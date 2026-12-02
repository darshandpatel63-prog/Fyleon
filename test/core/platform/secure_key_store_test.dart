import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/app/secure_sync_stack.dart';
import 'package:tuviboo/application/chat_poll_projector.dart';
import 'package:tuviboo/application/suvichar_projector.dart';
import 'package:tuviboo/core/crypto/crypto_errors.dart';
import 'package:tuviboo/core/crypto/device_key_directory.dart';
import 'package:tuviboo/core/crypto/op_signing.dart';
import 'package:tuviboo/core/crypto/package_crypto_service.dart';
import 'package:tuviboo/core/platform/keystore/secure_key_store.dart';
import 'package:tuviboo/core/sync/op_projector.dart';

import '../../application/test_env.dart';
import '../../support/fake_mesh.dart';

/// In-memory stand-in for the OS secret store, with switches to break it.
final class FakeBackend implements SecureStringBackend {
  final Map<String, String> data = <String, String>{};
  bool failRead = false;
  bool failWrite = false;
  bool failDelete = false;
  bool dropWrites = false; // pretends to write, keeps nothing
  Object error = StateError('boom');
  int writes = 0;

  @override
  Future<String?> read(String key) async {
    if (failRead) {
      throw error;
    }
    return data[key];
  }

  @override
  Future<void> write(String key, String value) async {
    writes++;
    if (failWrite) {
      throw error;
    }
    if (!dropWrites) {
      data[key] = value;
    }
  }

  @override
  Future<void> delete(String key) async {
    if (failDelete) {
      throw error;
    }
    data.remove(key);
  }
}

final class _LockedKeyring implements Exception {
  @override
  String toString() => 'PlatformException(KeyringLocked, keyring is locked)';
}

Uint8List bytes(List<int> v) => Uint8List.fromList(v);

void main() {
  late FakeBackend backend;
  late SecureKeyStore store;

  setUp(() {
    backend = FakeBackend();
    store = SecureKeyStore(backend: backend);
  });

  group('basics', () {
    test('every byte value survives a round trip', () async {
      final all = bytes(List<int>.generate(256, (i) => i));
      await store.write('k03.member_signing', all);
      expect(await store.read('k03.member_signing'), all);
    });

    test('a missing alias is null (and only a missing alias)', () async {
      expect(await store.read('nothing.here'), isNull);
    });

    test('write replaces, delete removes, deleting twice is fine', () async {
      await store.write('a', bytes(<int>[1, 2, 3]));
      await store.write('a', bytes(<int>[9, 9]));
      expect(await store.read('a'), bytes(<int>[9, 9]));
      await store.delete('a');
      expect(await store.read('a'), isNull);
      await store.delete('a');
    });

    test('values are namespaced and different namespaces do not clash',
        () async {
      await store.write('a', bytes(<int>[1]));
      expect(backend.data.keys.toList(), <String>['tuviboo.key.a']);
      final other = SecureKeyStore(backend: backend, namespace: 'other.');
      expect(await other.read('a'), isNull);
    });

    test('the real signing aliases are accepted', () async {
      await store.write(defaultSigningKeyAlias, bytes(<int>[1]));
      await store.write(SecureSyncStack.publicKeyAlias, bytes(<int>[2]));
      expect(await store.read(defaultSigningKeyAlias), bytes(<int>[1]));
    });

    test('bad aliases and empty keys are programmer errors', () async {
      for (final bad in <String>['', 'A', 'a b', '../x', 'a/b', "a'b", 'a' * 65]) {
        expect(() => store.read(bad), throwsArgumentError, reason: bad);
        expect(() => store.write(bad, bytes(<int>[1])), throwsArgumentError);
        expect(() => store.delete(bad), throwsArgumentError);
      }
      expect(() => store.write('a', Uint8List(0)), throwsArgumentError);
      expect(backend.writes, 0);
    });

    test('the stored text is base64 (no raw key bytes as text)', () async {
      await store.write('a', bytes(<int>[250, 251, 252]));
      expect(backend.data['tuviboo.key.a'], base64Encode(<int>[250, 251, 252]));
    });
  });

  group('fail closed (a broken store must never look like "no key")', () {
    test('a read error is thrown, not null', () async {
      backend.failRead = true;
      await expectLater(
          store.read('a'), throwsA(isA<KeyStoreException>()));
    });

    test('a corrupt stored value is an error, not null', () async {
      backend.data['tuviboo.key.a'] = 'not base64 !!!';
      await expectLater(store.read('a'), throwsA(isA<KeyStoreException>()));
      backend.data['tuviboo.key.a'] = '';
      await expectLater(store.read('a'), throwsA(isA<KeyStoreException>()));
    });

    test('write and delete errors are thrown', () async {
      backend.failWrite = true;
      await expectLater(
          store.write('a', bytes(<int>[1])), throwsA(isA<KeyStoreException>()));
      backend.failWrite = false;
      await store.write('a', bytes(<int>[1]));
      backend.failDelete = true;
      await expectLater(store.delete('a'), throwsA(isA<KeyStoreException>()));
    });

    test('a store that silently drops a write is caught by the read-back',
        () async {
      backend.dropWrites = true;
      await expectLater(
        store.write('a', bytes(<int>[1, 2])),
        throwsA(isA<KeyStoreException>()
            .having((e) => e.message, 'message', contains('did not keep'))),
      );
    });

    test('a store that changes the value is caught too', () async {
      backend.data['tuviboo.key.a'] = base64Encode(<int>[7]);
      backend.dropWrites = true; // keeps the OLD value
      await expectLater(store.write('a', bytes(<int>[1, 2])),
          throwsA(isA<KeyStoreException>()));
    });

    test('error text never carries the backend message or key material',
        () async {
      final secret = base64Encode(<int>[11, 22, 33, 44]);
      backend
        ..failWrite = true
        ..error = Exception('leak: $secret');
      await expectLater(
        store.write('a', bytes(<int>[11, 22, 33, 44])),
        throwsA(isA<KeyStoreException>()
            .having((e) => e.toString(), 'no key text', isNot(contains(secret)))
            .having((e) => e.toString(), 'no backend text',
                isNot(contains('leak')))),
      );
    });

    test('a locked keyring is classified as "locked", the rest as "failed"',
        () async {
      backend
        ..failRead = true
        ..error = _LockedKeyring();
      await expectLater(
        store.read('a'),
        throwsA(isA<KeyStoreException>()
            .having((e) => e.kind, 'kind', KeyStoreFailure.locked)),
      );
      backend.error = StateError('x');
      await expectLater(
        store.read('a'),
        throwsA(isA<KeyStoreException>()
            .having((e) => e.kind, 'kind', KeyStoreFailure.failed)),
      );
    });
  });

  group('device identity (SecureSyncStack.ensureDeviceKey)', () {
    late PackageCryptoService crypto;
    late FakeMeshNetwork network;

    SecureSyncStack stackWith(KeyStoreHolder holder) {
      final env = Env(nodeId: 'A');
      return SecureSyncStack.create(
        familyId: 'FAM1',
        clock: env.clock,
        opStore: env.ops,
        transport: network.add('A'),
        crypto: crypto,
        keyStore: holder.store,
        directory: InMemoryDeviceKeyDirectory(),
        families: env.families,
        joinRequests: env.joins,
        elections: env.elections,
        proposals: env.proposals,
        tasks: env.tasks,
        shopping: env.shoppingItems,
        statuses: env.statuses,
        events: env.eventItems,
        birthdays: env.birthdayItems,
        children: env.children,
        locations: env.locations,
        files: env.files,
        bridges: env.bridges,
        chats: env.chats,
        polls: env.polls,
        quotes: env.suvichaars,
        projector: CompositeProjector(<OpProjector>[
          ChatPollProjector(chats: env.chats, polls: env.polls),
          SuvichaarProjector(quotes: env.suvichaars),
        ]),
      );
    }

    setUp(() {
      crypto = PackageCryptoService();
      network = FakeMeshNetwork();
    });

    test('first run makes a key, later runs return the SAME key', () async {
      final holder = KeyStoreHolder(store);
      final first = await stackWith(holder).ensureDeviceKey();
      final second = await stackWith(holder).ensureDeviceKey();
      expect(second, first);
      expect(backend.writes, 2); // private + public, once
    });

    test('a failing store never creates a second identity', () async {
      final holder = KeyStoreHolder(store);
      final original = await stackWith(holder).ensureDeviceKey();
      final writesBefore = backend.writes;

      backend.failRead = true; // e.g. Keystore error after an OS update
      await expectLater(stackWith(holder).ensureDeviceKey(),
          throwsA(isA<KeyStoreException>()));
      expect(backend.writes, writesBefore, reason: 'must not write a new key');

      backend.failRead = false; // store works again
      expect(await stackWith(holder).ensureDeviceKey(), original);
    });

    test('a failing store on the very first run creates nothing', () async {
      backend.failRead = true;
      await expectLater(stackWith(KeyStoreHolder(store)).ensureDeviceKey(),
          throwsA(isA<KeyStoreException>()));
      expect(backend.writes, 0);
      expect(backend.data, isEmpty);
    });
  });
}

/// Tiny holder so the helper above reads clearly.
final class KeyStoreHolder {
  KeyStoreHolder(this.store);
  final SecureKeyStore store;
}
