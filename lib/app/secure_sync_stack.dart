/// The ONE place that wires signing, verification, authorization and sync
/// together. Using it is the only easy way to run the mesh, so nobody can
/// accidentally start sync without signature checks (T-26) or without role
/// checks (T-30).
///
/// Pure Dart (no Flutter): platform pieces (KeyStore, MeshTransport, stores)
/// are passed in.
///
/// Outgoing:  service -> [emitter] (signs) -> op store -> peers
/// Incoming:  peer -> [sync] (checks signature) -> op store -> [projector]
///            (checks role/authorization) -> inner projector -> local state
library;

import 'dart:typed_data';

import '../application/authorizing_projector.dart';
import '../application/bridge_projector.dart';
import '../application/child_profile_projector.dart';
import '../application/election_projector.dart';
import '../application/file_projector.dart';
import '../application/family_projector.dart';
import '../application/household_projector.dart';
import '../application/location_projector.dart';
import '../application/no_confidence_projector.dart';
import '../application/op_authorizer.dart';
import '../application/op_emitter.dart';
import '../core/contracts/contracts.dart';
import '../core/crypto/crypto_errors.dart';
import '../core/crypto/device_key_directory.dart';
import '../core/crypto/op_signing.dart';
import '../core/sync/op_projector.dart';
import '../core/sync/sync_service.dart';
import '../core/time/hlc.dart';
import '../domain/repositories.dart';

final class SecureSyncStack {
  SecureSyncStack._({
    required this.familyId,
    required this.deviceId,
    required this.crypto,
    required this.keyStore,
    required this.directory,
    required this.signer,
    required this.emitter,
    required this.projector,
    required this.familyProjector,
    required this.householdProjector,
    required this.childProjector,
    required this.locationProjector,
    required this.fileProjector,
    required this.bridgeProjector,
    required this.sync,
  });

  /// [familyId] is part of every signature (no replay across families).
  /// [clock] must use this device's id as its node id.
  factory SecureSyncStack.create({
    required String familyId,
    required HlcClock clock,
    required OpStore opStore,
    required MeshTransport transport,
    required CryptoService crypto,
    required KeyStore keyStore,
    required DeviceKeyDirectory directory,
    required FamilyRepository families,
    required JoinRequestRepository joinRequests,
    required ElectionRepository elections,
    required NoConfidenceRepository proposals,
    required TaskRepository tasks,
    required ShoppingRepository shopping,
    required StatusRepository statuses,
    required EventRepository events,
    required BirthdayRepository birthdays,
    required ChildProfileRepository children,
    required LocationRepository locations,
    required FileRepository files,
    required BridgeRepository bridges,
    required ChatRepository chats,
    required PollRepository polls,
    required SuvichaarRepository quotes,
    required OpProjector projector,
    AppLogger? logger,
  }) {
    final signer = KeyStoreOpSigner(
      crypto: crypto,
      keyStore: keyStore,
      familyId: familyId,
    );
    // Family structure has no per-field versions, so its projector keeps the
    // ops it sees (remote ones through the guard, local ones through the
    // emitter) and rebuilds the family from them.
    final familyProjector =
        FamilyProjector(families: families, joinRequests: joinRequests);
    // Everyday features (tasks, shopping, status, events, birthdays): same
    // idea, one rebuild per thing.
    final householdProjector = HouseholdProjector(
      tasks: tasks,
      shopping: shopping,
      statuses: statuses,
      events: events,
      birthdays: birthdays,
    );
    // A Little One's settings: rebuilt per child from the ops seen.
    final childProjector = ChildProfileProjector(children: children);
    // Who may see whose location (the points themselves are never in the log).
    final locationProjector = LocationProjector(locations: locations);
    // File announcements (the bytes travel separately).
    final fileProjector = FileProjector(files: files);
    // Family Bridge between our own devices (the other family's approval is
    // NOT replicated: it needs cross-family trust).
    final bridgeProjector = BridgeProjector(bridges: bridges);
    final guarded = AuthorizingProjector(
      inner: CompositeProjector(<OpProjector>[
        familyProjector,
        ElectionProjector(elections: elections),
        NoConfidenceProjector(proposals: proposals),
        householdProjector,
        childProjector,
        locationProjector,
        fileProjector,
        bridgeProjector,
        projector,
      ]),
      authorizer: FamilyOpAuthorizer(
        families: families,
        chats: chats,
        polls: polls,
        quotes: quotes,
        elections: elections,
        proposals: proposals,
        tasks: tasks,
        shopping: shopping,
        statuses: statuses,
        events: events,
        children: children,
        bridges: bridges,
      ),
      logger: logger,
    );
    final sync = SyncService(
      transport: transport,
      store: opStore,
      clock: clock,
      verifier: SignatureOpVerifier(
        crypto: crypto,
        directory: directory,
        familyId: familyId,
        logger: logger,
      ),
      projector: guarded,
      logger: logger,
    );
    return SecureSyncStack._(
      familyId: familyId,
      deviceId: clock.nodeId,
      crypto: crypto,
      keyStore: keyStore,
      directory: directory,
      signer: signer,
      emitter: OpEmitter(
        clock: clock,
        ops: opStore,
        signer: signer,
        localProjector: CompositeProjector(<OpProjector>[
          familyProjector,
          householdProjector,
          childProjector,
          locationProjector,
          fileProjector,
          bridgeProjector,
        ]),
      ),
      projector: guarded,
      familyProjector: familyProjector,
      householdProjector: householdProjector,
      childProjector: childProjector,
      locationProjector: locationProjector,
      fileProjector: fileProjector,
      bridgeProjector: bridgeProjector,
      sync: sync,
    );
  }

  final String familyId;
  final String deviceId;
  final CryptoService crypto;
  final KeyStore keyStore;
  final DeviceKeyDirectory directory;
  final OpSigner signer;

  /// Give THIS to every service; ops it writes are signed.
  final OpEmitter emitter;

  /// Exposes counters (denied, deferred...) for diagnostics and tests.
  final AuthorizingProjector projector;

  /// For the bootstrap: `restore` the stored family ops after a restart.
  final FamilyProjector familyProjector;
  final HouseholdProjector householdProjector;
  final ChildProfileProjector childProjector;
  final LocationProjector locationProjector;
  final FileProjector fileProjector;
  final BridgeProjector bridgeProjector;
  final SyncService sync;

  /// KeyStore alias of this device's public key (not secret; kept next to the
  /// private key so it can be shown again, for example when pairing).
  static const String publicKeyAlias = '$defaultSigningKeyAlias.pub';

  /// Creates this device's signing key on first run (K-03) and returns its
  /// public key, to be shared with the family during pairing. Running it again
  /// returns the same key. A half-present key pair is an error: silently
  /// making a new key would change this device's identity.
  Future<Uint8List> ensureDeviceKey() async {
    final privateKey = await keyStore.read(defaultSigningKeyAlias);
    final publicKey = await keyStore.read(publicKeyAlias);
    if (privateKey != null && publicKey != null) {
      return publicKey;
    }
    if (privateKey != null || publicKey != null) {
      throw const CryptoException('device key pair is incomplete');
    }
    final pair = await crypto.generateSigningKeyPair();
    await keyStore.write(defaultSigningKeyAlias, pair.privateKey);
    await keyStore.write(publicKeyAlias, pair.publicKey);
    return pair.publicKey;
  }
}
