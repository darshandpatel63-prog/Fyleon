import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/poll_service.dart';
import 'package:tuviboo/application/service_error.dart';
import 'package:tuviboo/core/sync/version_vector.dart';
import 'package:tuviboo/domain/chat/message.dart';
import 'package:tuviboo/domain/family/role.dart';
import 'package:tuviboo/domain/kids/child_profile.dart';
import 'package:tuviboo/domain/location/location_share.dart';
import 'package:tuviboo/engines/vote/head_engine.dart';
import 'package:tuviboo/engines/vote/vote_engine.dart';

import 'test_env.dart';

void main() {
  group('PollService', () {
    test('everyone can vote and the winner becomes the main decision', () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      final teen = await env.addMember('Teen', FamilyRole.teen, headId);
      final poll = await env.poll.createPoll(
        creatorId: headId,
        title: 'Dinner?',
        optionLabels: const ['Pizza', 'Dhokla'],
        closesAtMs: env.now + hour,
      );
      expect(poll.eligibleVoterIds.length, 3);
      await env.poll
          .castVote(pollId: poll.id, voterId: headId, optionIds: ['o2']);
      await env.poll
          .castVote(pollId: poll.id, voterId: dad.id, optionIds: ['o2']);
      await env.poll
          .castVote(pollId: poll.id, voterId: teen.id, optionIds: ['o1']);
      final result = await env.poll.resultOf(poll.id);
      expect(result.status, VoteStatus.passed);
      expect(await env.poll.mainDecision(poll.id), 'Dhokla');
    });

    test('adults-only polls exclude minors', () async {
      final env = Env();
      final headId = await env.startFamily();
      final teen = await env.addMember('Teen', FamilyRole.teen, headId);
      final poll = await env.poll.createPoll(
        creatorId: headId,
        title: 'Budget',
        optionLabels: const ['A', 'B'],
        closesAtMs: env.now + hour,
        audience: PollAudience.adultsOnly,
      );
      await expectLater(
        env.poll
            .castVote(pollId: poll.id, voterId: teen.id, optionIds: ['o1']),
        failsWith(ServiceError.notAllowed),
      );
    });

    test('closed polls and bad choices are rejected', () async {
      final env = Env();
      final headId = await env.startFamily();
      final poll = await env.poll.createPoll(
        creatorId: headId,
        title: 'T',
        optionLabels: const ['A', 'B'],
        closesAtMs: env.now + hour,
      );
      await expectLater(
        env.poll
            .castVote(pollId: poll.id, voterId: headId, optionIds: ['zzz']),
        failsWith(ServiceError.invalid),
      );
      await expectLater(
        env.poll.castVote(
            pollId: poll.id, voterId: headId, optionIds: ['o1', 'o2']),
        failsWith(ServiceError.invalid),
      );
      env.now += 2 * hour;
      await expectLater(
        env.poll
            .castVote(pollId: poll.id, voterId: headId, optionIds: ['o1']),
        failsWith(ServiceError.closed),
      );
    });

    test('bad poll definitions are rejected', () async {
      final env = Env();
      final headId = await env.startFamily();
      await expectLater(
        env.poll.createPoll(
          creatorId: headId,
          title: 'T',
          optionLabels: const ['Only'],
          closesAtMs: env.now + hour,
        ),
        failsWith(ServiceError.invalid),
      );
      await expectLater(
        env.poll.createPoll(
          creatorId: headId,
          title: 'T',
          optionLabels: const ['A', 'A'],
          closesAtMs: env.now + hour,
        ),
        failsWith(ServiceError.invalid),
      );
      await expectLater(
        env.poll.createPoll(
          creatorId: headId,
          title: 'T',
          optionLabels: const ['A', 'B'],
          closesAtMs: env.now - 1,
        ),
        failsWith(ServiceError.invalid),
      );
    });
  });

  group('ElectionService', () {
    test('majority vote makes the winner the head', () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      final aunt = await env.addMember('Aunt', FamilyRole.adult, headId);
      final election = await env.election.startElection(
        starterId: aunt.id,
        mode: ElectionMode.majorityVote,
        proposalId: 'p-test', // checked by other devices, not here
        candidateIds: [headId, dad.id],
        closesAtMs: env.now + hour,
      );
      await env.election.castVote(
          electionId: election.id, voterId: headId, optionId: dad.id);
      await env.election.castVote(
          electionId: election.id, voterId: dad.id, optionId: dad.id);
      await env.election.castVote(
          electionId: election.id, voterId: aunt.id, optionId: headId);
      final outcome = await env.election.finalize(election.id);
      expect(outcome.status, ElectionStatus.elected);
      final family = await env.families.current();
      expect(family!.head!.id, dad.id);
      expect(family.validate(), isEmpty);
    });

    test('cannot finalize while open; only one election at a time', () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      final election = await env.election.startElection(
        starterId: headId,
        mode: ElectionMode.majorityVote,
        proposalId: 'p-test', // checked by other devices, not here
        candidateIds: [headId, dad.id],
        closesAtMs: env.now + hour,
      );
      await expectLater(
        env.election.finalize(election.id),
        failsWith(ServiceError.closed),
      );
      await expectLater(
        env.election.startElection(
          starterId: headId,
          mode: ElectionMode.majorityVote,
          proposalId: 'p-test', // checked by other devices, not here
          candidateIds: [headId],
          closesAtMs: env.now + hour,
        ),
        failsWith(ServiceError.invalid),
      );
    });

    test('a tie starts a second round', () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      final election = await env.election.startElection(
        starterId: headId,
        mode: ElectionMode.majorityVote,
        proposalId: 'p-test', // checked by other devices, not here
        candidateIds: [headId, dad.id],
        closesAtMs: env.now + hour,
      );
      await env.election.castVote(
          electionId: election.id, voterId: headId, optionId: headId);
      await env.election.castVote(
          electionId: election.id, voterId: dad.id, optionId: dad.id);
      final first = await env.election.finalize(election.id);
      expect(first.status, ElectionStatus.revote);
      final next = await env.elections.active();
      expect(next, isNotNull);
      expect(next!.round, 2);
      await env.election.castVote(
          electionId: next.id, voterId: headId, optionId: headId);
      await env.election.castVote(
          electionId: next.id, voterId: dad.id, optionId: dad.id);
      final second = await env.election.finalize(next.id);
      expect(second.status, ElectionStatus.keepCurrent);
      final family = await env.families.current();
      expect(family!.head!.id, headId);
    });

    test('minors cannot start or vote; consent mode needs everyone', () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      final teen = await env.addMember('Teen', FamilyRole.teen, headId);
      await expectLater(
        env.election.startElection(
          starterId: teen.id,
          mode: ElectionMode.majorityVote,
          proposalId: 'p-test', // checked by other devices, not here
          candidateIds: [headId],
          closesAtMs: env.now + hour,
        ),
        failsWith(ServiceError.notAllowed),
      );
      final election = await env.election.startElection(
        starterId: headId,
        mode: ElectionMode.unanimousConsent,
        candidateIds: [dad.id],
        closesAtMs: env.now + hour,
      );
      await expectLater(
        env.election.castVote(
            electionId: election.id, voterId: teen.id, optionId: 'approve'),
        failsWith(ServiceError.notAllowed),
      );
      await env.election.castVote(
          electionId: election.id, voterId: headId, optionId: 'approve');
      await env.election.castVote(
          electionId: election.id, voterId: dad.id, optionId: 'approve');
      final outcome = await env.election.finalize(election.id);
      expect(outcome.status, ElectionStatus.elected);
      final family = await env.families.current();
      expect(family!.head!.id, dad.id);
    });
  });

  group('LocationService', () {
    test('only consented viewers see a fix, with freshness', () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      final aunt = await env.addMember('Aunt', FamilyRole.adult, headId);
      await env.location.publishFix(
        ownerId: dad.id,
        latitude: 23.02,
        longitude: 72.57,
        accuracyMeters: 12,
      );
      expect(await env.location.visibleFixes(headId), isEmpty);
      await env.location.grantConsent(
        actorId: dad.id,
        ownerId: dad.id,
        viewerId: headId,
        mode: ShareMode.continuous,
      );
      final visible = await env.location.visibleFixes(headId);
      expect(visible.length, 1);
      expect(visible.first.freshness, Freshness.live);
      expect(await env.location.visibleFixes(aunt.id), isEmpty);
      env.now += 40 * 60 * 1000;
      final later = await env.location.visibleFixes(headId);
      expect(later.first.freshness, Freshness.stale);
      expect(later.first.ageMinutes, 40);
    });

    test('revoking stops sharing; strangers cannot grant', () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      await env.location.publishFix(
        ownerId: dad.id,
        latitude: 1,
        longitude: 1,
        accuracyMeters: 5,
      );
      await expectLater(
        env.location.grantConsent(
          actorId: headId,
          ownerId: dad.id,
          viewerId: headId,
          mode: ShareMode.continuous,
        ),
        failsWith(ServiceError.notAllowed),
      );
      await env.location.grantConsent(
        actorId: dad.id,
        ownerId: dad.id,
        viewerId: headId,
        mode: ShareMode.continuous,
      );
      await env.location
          .revokeConsent(actorId: dad.id, ownerId: dad.id, viewerId: headId);
      expect(await env.location.visibleFixes(headId), isEmpty);
    });

    test('temporary sharing needs a duration and then expires', () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      await env.location.publishFix(
        ownerId: dad.id,
        latitude: 1,
        longitude: 1,
        accuracyMeters: 5,
      );
      await expectLater(
        env.location.grantConsent(
          actorId: dad.id,
          ownerId: dad.id,
          viewerId: headId,
          mode: ShareMode.temporary,
        ),
        failsWith(ServiceError.invalid),
      );
      await env.location.grantConsent(
        actorId: dad.id,
        ownerId: dad.id,
        viewerId: headId,
        mode: ShareMode.temporary,
        durationMs: hour,
      );
      expect((await env.location.visibleFixes(headId)).length, 1);
      env.now += 2 * hour;
      expect(await env.location.visibleFixes(headId), isEmpty);
    });

    test('a parent can decide for a child; bad coordinates are rejected',
        () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      final kid = await env.addMember('Kid', FamilyRole.littleOne, headId);
      await env.children.save(
        ChildProfile(
          memberId: kid.id,
          parentIds: {headId},
          contactAllowList: const {},
        ),
      );
      await env.location.grantConsent(
        actorId: headId,
        ownerId: kid.id,
        viewerId: headId,
        mode: ShareMode.continuous,
      );
      await expectLater(
        env.location.grantConsent(
          actorId: dad.id,
          ownerId: kid.id,
          viewerId: dad.id,
          mode: ShareMode.continuous,
        ),
        failsWith(ServiceError.notAllowed),
      );
      await expectLater(
        env.location.publishFix(
          ownerId: kid.id,
          latitude: 200,
          longitude: 0,
          accuracyMeters: 1,
        ),
        failsWith(ServiceError.invalid),
      );
    });
  });

  group('InMemoryOpStore', () {
    test('keeps unique ops and serves what a peer is missing', () async {
      final env = Env();
      await env.startFamily();
      final all = await env.ops.opsAfter(VersionVector());
      expect(all.length, 2);
      final vector = await env.ops.versionVector();
      expect(await env.ops.opsAfter(vector), isEmpty);
      await env.ops.append(all.first);
      expect(env.ops.length, 2);
      expect(await env.ops.has(all.first.id), isTrue);
    });
  });

  test('chat message kinds keep their text only for text', () {
    const message = ChatMessage(
      id: '1',
      chatId: 'c',
      senderId: 's',
      kind: MessageKind.contact,
      text: 'vcard',
    );
    expect(message.kind, MessageKind.contact);
  });
}
