import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/chat_service.dart';
import 'package:tuviboo/application/file_share_service.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/domain/chat/message.dart';
import 'package:tuviboo/domain/files/shared_file.dart';

import '../application/test_env.dart';
import '../support/two_phones.dart';

/// File announcements between two real phones. The bytes travel separately;
/// only the description (name, size, hash) is an op.
void main() {
  final hash = 'c' * 64;

  ChatService chatOn(Env phone, TwoPhones p) => ChatService(
        families: phone.families,
        chats: phone.chats,
        children: phone.children,
        emitter: phone == p.a ? p.stackA.emitter : p.stackB.emitter,
      );

  FileShareService filesOn(Env phone, TwoPhones p) => FileShareService(
        families: phone.families,
        chats: phone.chats,
        files: phone.files,
        chatService: chatOn(phone, p),
        emitter: phone == p.a ? p.stackA.emitter : p.stackB.emitter,
        nowMs: () => phone.now,
      );

  test("a file announced on one phone shows up on the other", () async {
    final p = await TwoPhones.create();
    final (:momId, :dad) = await p.shareFamilyWithDad();
    final chat = await chatOn(p.a, p)
        .createChat(creatorId: momId, memberIds: {dad.id}, title: 'Home');
    final file = await filesOn(p.a, p).announceFile(
      chatId: chat.id,
      senderId: momId,
      name: 'Holiday.pdf',
      sizeBytes: 4 * 1024 * 1024,
      sha256Hex: hash,
    );
    await p.pull(p.stackA, p.stackB, 'A', 3); // chat, message, file

    final seen = (await p.b.files.findFile(file.id))!;
    expect(seen.name, 'Holiday.pdf');
    expect(seen.sha256Hex, hash);
    expect(seen.senderId, momId);
    expect((await p.b.files.filesOfChat(chat.id)).length, 1);
    expect(p.stackB.projector.denied, 0);
    expect(p.stackB.projector.pendingDeferred, 0);
  });

  test("a file claiming to be from someone else is refused", () async {
    final p = await TwoPhones.create();
    final (:momId, :dad) = await p.shareFamilyWithDad();
    final chat = await chatOn(p.a, p)
        .createChat(creatorId: momId, memberIds: {dad.id});
    await chatOn(p.a, p).sendMessage(
        chatId: chat.id, senderId: momId, text: 'f-x', kind: MessageKind.file);
    await p.stackA.emitter.emit(
      entity: 'file',
      entityId: 'f-x',
      kind: OpKind.add,
      authorMemberId: momId,
      payload: SharedFile(
        id: 'f-x',
        chatId: chat.id,
        senderId: dad.id, // not the author
        name: 'x.pdf',
        sizeBytes: 10,
        sha256Hex: hash,
        chunkSize: 262144,
        createdAtMs: p.a.now,
      ).toJson(),
    );
    await p.pull(p.stackA, p.stackB, 'A', 3);
    expect(p.stackB.projector.denied, 1);
    expect(await p.b.files.findFile('f-x'), isNull);
  });

  test("another member's later claim on the same file id cannot replace it",
      () async {
    final p = await TwoPhones.create();
    final (:momId, :dad) = await p.shareFamilyWithDad();
    final chat = await chatOn(p.a, p)
        .createChat(creatorId: momId, memberIds: {dad.id});
    final real = await filesOn(p.a, p).announceFile(
      chatId: chat.id,
      senderId: momId,
      name: 'Real.pdf',
      sizeBytes: 1000,
      sha256Hex: hash,
    );
    await p.pull(p.stackA, p.stackB, 'A', 3);

    // Dad's modified app writes his OWN message and file op for Mom's file id.
    await chatOn(p.b, p).sendMessage(
        chatId: chat.id,
        senderId: dad.id,
        text: real.id,
        kind: MessageKind.file);
    await p.stackB.emitter.emit(
      entity: 'file',
      entityId: real.id,
      kind: OpKind.add,
      authorMemberId: dad.id,
      payload: SharedFile(
        id: real.id,
        chatId: chat.id,
        senderId: dad.id,
        name: 'Fake.pdf',
        sizeBytes: 999,
        sha256Hex: 'd' * 64,
        chunkSize: 262144,
        createdAtMs: p.b.now,
      ).toJson(),
    );
    await p.pull(p.stackB, p.stackA, 'B', 2);

    // Mom's phone merges it with ITS OWN earlier announcement: hers is older.
    expect((await p.a.files.findFile(real.id))!.name, 'Real.pdf');
    expect((await p.b.files.findFile(real.id))!.name, 'Real.pdf');
  });
}
