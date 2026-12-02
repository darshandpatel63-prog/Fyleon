/// Receive-side rules for `file` announcements: the same checks
/// FileShareService makes on the sender's phone, made again on every device,
/// because a modified app could skip them (a program sent to a Little One, a
/// name with path tricks, a size no plan allows).
library;

import '../core/sync/op.dart';
import '../domain/chat/message.dart';
import '../domain/family/family.dart';
import '../domain/family/role.dart';
import '../domain/files/shared_file.dart';
import '../domain/repositories.dart';
import 'file_share_service.dart';
import 'op_authorizer.dart';

final class FileAnnouncementRules {
  const FileAnnouncementRules({required this.chats});

  final ChatRepository chats;

  /// How far the file's own time may be from the op's time.
  static const int maxClockGapMs = 10 * 60 * 1000;

  Future<OpAuth> authorize(Op op, Family? family) async {
    if (family == null) {
      return const OpAuth.defer('no_family');
    }
    final author = family.memberById(op.authorMemberId);
    if (author == null) {
      return const OpAuth.defer('unknown_author');
    }
    if (op.kind != OpKind.add) {
      return const OpAuth.deny('kind_not_supported');
    }
    final SharedFile file;
    try {
      file = SharedFile.fromJson(op.payload);
    } on Object {
      return const OpAuth.deny('bad_shape');
    }
    if (file.id != op.entityId ||
        file.sizeBytes <= 0 ||
        file.sizeBytes > FileRules.maxFileBytes ||
        file.chunkSize < 1 ||
        file.chunkSize > FileShareService.maxChunkSize ||
        !FileRules.isSha256Hex(file.sha256Hex) ||
        (file.createdAtMs - op.stamp.wallMs).abs() > maxClockGapMs) {
      return const OpAuth.deny('bad_shape');
    }
    if (file.senderId != author.id) {
      return const OpAuth.deny('sender_mismatch');
    }
    if (FileRules.sanitizeName(file.name) != file.name) {
      return const OpAuth.deny('unsafe_name');
    }
    final chat = await chats.findChat(file.chatId);
    if (chat == null) {
      return const OpAuth.defer('chat_unknown');
    }
    if (!chat.memberIds.contains(author.id)) {
      return const OpAuth.deny('not_in_chat');
    }
    final withLittleOne = chat.memberIds.any(
      (id) => family.memberById(id)?.role == FamilyRole.littleOne,
    );
    if (withLittleOne &&
        (FileRules.riskOf(file.name) == FileRisk.caution ||
            FileRules.kindOf(file.name) == FileKind.other)) {
      return const OpAuth.deny('type_not_allowed');
    }
    // The announcement must belong to a message this sender really wrote;
    // otherwise someone could attach their own file to another's message.
    final messages = await chats.messages(file.chatId);
    final linked = messages.any(
      (m) =>
          m.kind == MessageKind.file &&
          m.text == file.id &&
          m.senderId == author.id,
    );
    return linked ? const OpAuth.allow() : const OpAuth.defer('message_unknown');
  }
}
