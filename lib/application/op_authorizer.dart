/// Receive-side authorization (T-30). A valid signature proves WHO wrote an
/// op; these rules decide whether that member was ALLOWED to. They mirror the
/// checks the local services already do, so a modified app cannot skip them
/// by sending ops directly.
///
/// Three outcomes:
/// - allow: apply it.
/// - deny: never apply (final; the reason is a code, never content).
/// - defer: state needed for the decision has not arrived yet (for example
///   the chat or poll); try again later.
///
/// Fail closed: an entity without a rule here is denied, so a new projector
/// can never apply ops that nobody wrote rules for (see the guard test).
library;

import '../core/sync/op.dart';
import '../domain/family/family.dart';
import '../domain/family/member.dart';
import '../domain/family/role.dart';
import '../domain/repositories.dart';
import '../domain/suvichar/suvichar.dart';
import '../engines/vote/vote_engine.dart';
import 'bridge_rules.dart';
import 'calendar_rules.dart';
import 'child_rules.dart';
import 'election_rules.dart';
import 'file_rules.dart';
import 'household_rules.dart';
import 'location_rules.dart';
import 'family_structure_rules.dart';
import 'no_confidence_rules.dart';

enum AuthDecision { allow, deny, defer }

final class OpAuth {
  const OpAuth.allow()
      : decision = AuthDecision.allow,
        reason = 'ok';
  const OpAuth.deny(this.reason) : decision = AuthDecision.deny;
  const OpAuth.defer(this.reason) : decision = AuthDecision.defer;

  final AuthDecision decision;
  final String reason;
}

abstract interface class OpAuthorizer {
  Future<OpAuth> authorize(Op op);
}

final class FamilyOpAuthorizer implements OpAuthorizer {
  FamilyOpAuthorizer({
    required this.families,
    required this.chats,
    required this.polls,
    required this.quotes,
    required this.elections,
    required this.proposals,
    required this.tasks,
    required this.shopping,
    required this.statuses,
    required this.events,
    required this.children,
    required this.bridges,
  })  : _structure = FamilyStructureRules(elections: elections),
        _elections = ElectionRules(elections: elections, proposals: proposals),
        _noConfidence = NoConfidenceRules(proposals: proposals),
        _household = HouseholdRules(
          tasks: tasks,
          shopping: shopping,
          statuses: statuses,
          children: children,
        ),
        _calendar = CalendarRules(events: events, children: children),
        _location = LocationRules(children: children),
        _files = FileAnnouncementRules(chats: chats),
        _bridge = BridgeRules(bridges: bridges, children: children);

  /// Entities that have rules. Every entity a projector applies must be here.
  static const Set<String> knownEntities = <String>{
    'chat',
    'message',
    'poll',
    'ballot',
    'suvichar',
    'family',
    'member',
    'join',
    'election',
    'electionBallot',
    'noConfidence',
    'noConfidenceVote',
    'task',
    'shopping',
    'status',
    'event',
    'birthday',
    'child',
    'locationConsent',
    'file',
    'bridgeApproval',
  };

  final FamilyRepository families;
  final ChatRepository chats;
  final PollRepository polls;
  final SuvichaarRepository quotes;
  final ElectionRepository elections;
  final NoConfidenceRepository proposals;
  final TaskRepository tasks;
  final ShoppingRepository shopping;
  final StatusRepository statuses;
  final EventRepository events;
  final ChildProfileRepository children;
  final BridgeRepository bridges;
  final FamilyStructureRules _structure;
  final ElectionRules _elections;
  final NoConfidenceRules _noConfidence;
  final HouseholdRules _household;
  final CalendarRules _calendar;
  final LocationRules _location;
  final FileAnnouncementRules _files;
  final BridgeRules _bridge;

  @override
  Future<OpAuth> authorize(Op op) async {
    if (!knownEntities.contains(op.entity)) {
      return const OpAuth.deny('no_rule_for_entity');
    }
    // Family structure comes first: its rules must also work while this
    // device has no family yet (bootstrap) or when the author is not a
    // member yet (a join request).
    if (op.entity == 'family' || op.entity == 'member' || op.entity == 'join') {
      return _structure.authorize(op, await families.current());
    }
    if (op.entity == 'election' || op.entity == 'electionBallot') {
      return _elections.authorize(op, await families.current());
    }
    if (op.entity == 'noConfidence' || op.entity == 'noConfidenceVote') {
      return _noConfidence.authorize(op, await families.current());
    }
    if (op.entity == 'task' || op.entity == 'shopping' || op.entity == 'status') {
      return _household.authorize(op, await families.current());
    }
    if (op.entity == 'bridgeApproval') {
      return _bridge.authorize(op, await families.current());
    }
    if (op.entity == 'file') {
      return _files.authorize(op, await families.current());
    }
    if (op.entity == 'locationConsent') {
      return _location.authorize(op, await families.current());
    }
    if (op.entity == 'child') {
      return const ChildRules().authorize(op, await families.current());
    }
    if (op.entity == 'event' || op.entity == 'birthday') {
      return _calendar.authorize(op, await families.current());
    }
    final family = await families.current();
    if (family == null) {
      return const OpAuth.defer('no_family');
    }
    final author = family.memberById(op.authorMemberId);
    if (author == null) {
      return const OpAuth.defer('unknown_author');
    }
    switch (op.entity) {
      case 'chat':
        return _chat(op, family, author);
      case 'message':
        return _message(op, author);
      case 'poll':
        return _poll(op, family);
      case 'ballot':
        return _ballot(op, author);
      default:
        return _suvichar(op, author);
    }
  }

  Future<OpAuth> _chat(Op op, Family family, Member author) async {
    if (op.kind != OpKind.add) {
      return const OpAuth.deny('kind_not_supported');
    }
    final members = _strings(op.payload['members']);
    if (members == null) {
      return const OpAuth.deny('bad_shape');
    }
    if (!members.contains(author.id)) {
      return const OpAuth.deny('creator_not_in_chat');
    }
    if (members.any((id) => family.memberById(id) == null)) {
      // The member's own op may simply not have arrived yet.
      return const OpAuth.defer('member_unknown');
    }
    // A Little One only chats with parents and the allow-list (spec 02): the
    // sender's app checks it, so every other device checks it again.
    for (final id in members) {
      if (family.memberById(id)!.role != FamilyRole.littleOne) {
        continue;
      }
      final profile = await children.find(id);
      if (profile == null) {
        return const OpAuth.defer('child_profile_unknown');
      }
      if (members.any((other) => other != id && !profile.canContact(other))) {
        return const OpAuth.deny('child_contact_not_allowed');
      }
    }
    return const OpAuth.allow();
  }

  Future<OpAuth> _message(Op op, Member author) async {
    final text = op.payload['text'];
    if (text != null && text is! String) {
      return const OpAuth.deny('bad_shape');
    }
    if (op.kind == OpKind.append) {
      final sender = op.payload['sender'];
      final chatId = op.payload['chat'];
      if (op.payload['id'] != op.entityId || sender is! String || chatId is! String) {
        return const OpAuth.deny('bad_shape');
      }
      if (sender != author.id) {
        return const OpAuth.deny('sender_mismatch');
      }
      final chat = await chats.findChat(chatId);
      if (chat == null) {
        return const OpAuth.defer('chat_unknown');
      }
      if (!chat.memberIds.contains(author.id)) {
        return const OpAuth.deny('not_in_chat');
      }
      return const OpAuth.allow();
    }
    final existing = await chats.findMessage(op.entityId);
    if (existing == null) {
      return const OpAuth.defer('message_unknown');
    }
    if (existing.senderId != author.id) {
      return const OpAuth.deny('not_sender');
    }
    return const OpAuth.allow();
  }

  Future<OpAuth> _poll(Op op, Family family) async {
    if (op.kind != OpKind.add) {
      return const OpAuth.deny('kind_not_supported');
    }
    final payload = op.payload;
    final title = payload['title'];
    final options = _strings(payload['options']);
    final voters = _strings(payload['voters']);
    final closesAt = payload['closesAt'];
    final rule = payload['rule'];
    final quorum = payload['quorum'] ?? 0;
    final maxChoices = payload['maxChoices'] ?? 1;
    if (title is! String ||
        title.trim().isEmpty ||
        options == null ||
        options.length < 2 ||
        options.toSet().length != options.length ||
        voters == null ||
        voters.isEmpty ||
        closesAt is! int ||
        rule is! String ||
        !VoteRule.values.any((r) => r.name == rule) ||
        quorum is! int ||
        quorum < 0 ||
        quorum > 100 ||
        maxChoices is! int ||
        maxChoices < 1 ||
        maxChoices > options.length) {
      return const OpAuth.deny('bad_shape');
    }
    if (voters.any((id) => family.memberById(id) == null)) {
      return const OpAuth.deny('unknown_voter');
    }
    return const OpAuth.allow();
  }

  Future<OpAuth> _ballot(Op op, Member author) async {
    if (op.kind != OpKind.set) {
      return const OpAuth.deny('kind_not_supported');
    }
    final parts = op.entityId.split('/');
    final chosen = _strings(op.payload['options']);
    if (parts.length != 2 || chosen == null || chosen.isEmpty) {
      return const OpAuth.deny('bad_shape');
    }
    if (parts[1] != author.id) {
      return const OpAuth.deny('voter_mismatch');
    }
    final poll = await polls.findPoll(parts[0]);
    if (poll == null) {
      return const OpAuth.defer('poll_unknown');
    }
    if (!poll.eligibleVoterIds.contains(author.id)) {
      return const OpAuth.deny('not_eligible');
    }
    if (op.stamp.wallMs >= poll.closesAtMs) {
      return const OpAuth.deny('poll_closed');
    }
    final valid = <String>{for (final option in poll.options) option.id};
    if (chosen.length > poll.maxChoices ||
        chosen.toSet().length != chosen.length ||
        !chosen.every(valid.contains)) {
      return const OpAuth.deny('bad_choice');
    }
    return const OpAuth.allow();
  }

  Future<OpAuth> _suvichar(Op op, Member author) async {
    if (op.kind == OpKind.add) {
      final payload = op.payload;
      if (payload['id'] != op.entityId ||
          payload['text'] is! String ||
          payload['givenBy'] is! String ||
          payload['createdAt'] is! int ||
          payload['version'] is! String) {
        return const OpAuth.deny('bad_shape');
      }
      if (payload['givenBy'] != author.id) {
        return const OpAuth.deny('giver_mismatch');
      }
      final channel = SuvichaarChannel.values.firstWhere(
        (c) => c.name == payload['channel'],
        orElse: () => SuvichaarChannel.family,
      );
      return _mayChange(author, channel)
          ? const OpAuth.allow()
          : const OpAuth.deny('not_allowed');
    }
    if (op.kind != OpKind.set && op.kind != OpKind.remove) {
      return const OpAuth.deny('kind_not_supported');
    }
    final existing = await quotes.find(op.entityId);
    if (existing == null) {
      return const OpAuth.defer('quote_unknown');
    }
    if (!_mayChange(author, existing.channel)) {
      return const OpAuth.deny('not_allowed');
    }
    if (op.kind == OpKind.set) {
      final editedBy = op.payload['editedBy'];
      final honest = editedBy == null
          ? existing.givenById == author.id
          : editedBy == author.id;
      if (!honest) {
        return const OpAuth.deny('edit_attribution');
      }
    }
    return const OpAuth.allow();
  }

  /// Same rule as SuvichaarService: kids channel = adults, otherwise any
  /// member except a little one.
  bool _mayChange(Member member, SuvichaarChannel channel) =>
      channel == SuvichaarChannel.kids
          ? member.role.isAdult
          : member.role != FamilyRole.littleOne;

  /// A list made only of strings, otherwise null.
  List<String>? _strings(Object? value) {
    if (value is! List) {
      return null;
    }
    final out = <String>[];
    for (final item in value) {
      if (item is! String) {
        return null;
      }
      out.add(item);
    }
    return out;
  }
}
