import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:twake_chat/data/seen_by/repositories/message_readers_repository_impl.dart';
import 'package:twake_chat/domain/seen_by/entities/message_reader.dart';
import 'package:twake_chat/domain/seen_by/entities/seen_by_message.dart';
import 'package:twake_chat/domain/seen_by/exceptions/seen_by_exception.dart';
import 'package:twake_chat/domain/seen_by/policy/message_readers_policy.dart';

import 'message_readers_repository_impl_test.mocks.dart';

class _MessageReadersHarness {
  _MessageReadersHarness() : this._(MockClient(), MockDatabaseApi());

  _MessageReadersHarness._(this.client, this.database)
    : room = Room(id: roomId, client: client) {
    when(client.getRoomById(roomId)).thenReturn(room);
    when(client.userID).thenReturn(ownUserId);
    when(client.ignoredUsers).thenReturn([ignored]);
    when(client.database).thenReturn(database);
    when(
      database.getEventIdList(room),
    ).thenAnswer((_) async => [newest, target, older]);
    setMembers({userA: joined, userB: joined, userC: joined});
  }

  static const roomId = '!room:example.com';
  static const ownUserId = '@me:example.com';
  static const sender = '@sender:example.com';
  static const ignored = '@ignored:example.com';
  static const left = '@left:example.com';
  static const userA = '@a:example.com';
  static const userB = '@b:example.com';
  static const userC = '@c:example.com';
  static const newest = r'$newest';
  static const target = r'$target';
  static const older = r'$older';
  static const threadRoot = r'$root';
  static const readTs = 1000;
  static const joined = <String, dynamic>{'membership': 'join'};

  final MockClient client;

  final MockDatabaseApi database;

  final Room room;

  LatestReceiptStateForTimeline _timeline(Map<String, String> eventIdByUser) =>
      LatestReceiptStateForTimeline(
        ownPrivate: null,
        ownPublic: null,
        latestOwnReceipt: null,
        otherUsers: eventIdByUser.map(
          (userId, eventId) =>
              MapEntry(userId, LatestReceiptStateData(eventId, readTs)),
        ),
      );

  void setReceipts({
    Map<String, String> global = const {},
    Map<String, String> mainThread = const {},
    Map<String, String> inThreadRoot = const {},
  }) {
    room.receiptState = LatestReceiptState(
      global: _timeline(global),
      mainThread: mainThread.isEmpty ? null : _timeline(mainThread),
      byThread: {threadRoot: _timeline(inThreadRoot)},
    );
  }

  void setMembers(Map<String, Map<String, dynamic>> contentByUser) {
    room.states[EventTypes.RoomMember] = contentByUser.map(
      (userId, content) => MapEntry(
        userId,
        Event(
          eventId: '\$member_$userId',
          senderId: userId,
          stateKey: userId,
          type: EventTypes.RoomMember,
          content: content,
          originServerTs: DateTime.fromMillisecondsSinceEpoch(0),
          room: room,
        ),
      ),
    );
  }

  SeenByMessage message({String? threadRootId}) => SeenByMessage(
    roomId: roomId,
    eventId: target,
    senderId: sender,
    threadRootId: threadRootId,
  );

  Future<List<MessageReader>> readersOf({String? threadRootId}) =>
      MessageReadersRepositoryImpl(
        client,
        const MessageReadersPolicy(),
      ).readersOf(message(threadRootId: threadRootId));

  Future<List<String>> readerIds({String? threadRootId}) async {
    final readers = await readersOf(threadRootId: threadRootId);
    return readers.map((reader) => reader.userId).toList();
  }

  Future<void> expectThreadedReaders({
    String? threadRootId,
    required Set<String> expected,
  }) async {
    setReceipts(
      global: {userC: newest},
      mainThread: {userA: newest},
      inThreadRoot: {userB: newest},
    );

    expect((await readerIds(threadRootId: threadRootId)).toSet(), expected);
  }

  Future<void> expectRoomNotFound(Client? activeClient) => expectLater(
    MessageReadersRepositoryImpl(
      activeClient,
      const MessageReadersPolicy(),
    ).readersOf(message()),
    throwsA(
      isA<SeenByRoomNotFoundException>().having(
        (e) => e.roomId,
        'roomId',
        roomId,
      ),
    ),
  );

  Future<void> listsAReaderWithNameAvatarAndReadTime() async {
    setReceipts(global: {userA: newest});
    setMembers({
      userA: {
        'membership': 'join',
        'displayname': 'Alice',
        'avatar_url': 'mxc://x/a',
      },
    });

    expect(await readersOf(), [
      MessageReader(
        userId: userA,
        displayName: 'Alice',
        avatarUri: Uri.parse('mxc://x/a'),
        readAt: DateTime.fromMillisecondsSinceEpoch(readTs),
      ),
    ]);
  }

  Future<void> leavesOutSenderIgnoredAndLeftUsers() async {
    setReceipts(
      global: {sender: newest, ignored: newest, left: newest, userA: newest},
    );
    setMembers({
      userA: joined,
      left: {'membership': 'leave'},
    });

    expect(await readerIds(), [userA]);
  }

  Future<void> threadReplyIgnoresMainThreadReceipts() =>
      expectThreadedReaders(threadRootId: threadRoot, expected: {userB, userC});

  Future<void> mainTimelineReadsGlobalAndMainThread() =>
      expectThreadedReaders(expected: {userA, userC});

  Future<void> failedEventOrderFallsBackToExactReceipts() async {
    when(database.getEventIdList(room)).thenThrow(Exception());
    setReceipts(global: {userA: target, userB: newest});

    expect(await readerIds(), [userA]);
  }

  Future<void> unknownRoomThrows() {
    when(client.getRoomById(roomId)).thenReturn(null);
    return expectRoomNotFound(client);
  }

  Future<void> noActiveClientThrows() => expectRoomNotFound(null);
}

@GenerateNiceMocks([MockSpec<Client>(), MockSpec<DatabaseApi>()])
void main() {
  late _MessageReadersHarness harness;

  setUp(() => harness = _MessageReadersHarness());

  test(
    'lists a reader with name, avatar and read time',
    () => harness.listsAReaderWithNameAvatarAndReadTime(),
  );
  test(
    'leaves out the sender, ignored and left users',
    () => harness.leavesOutSenderIgnoredAndLeftUsers(),
  );
  test(
    'a main-thread receipt does not cover a thread reply',
    () => harness.threadReplyIgnoresMainThreadReceipts(),
  );
  test(
    'a main-timeline message reads global and main thread',
    () => harness.mainTimelineReadsGlobalAndMainThread(),
  );
  test(
    'a failed event-order read falls back to exact receipts',
    () => harness.failedEventOrderFallsBackToExactReceipts(),
  );
  test(
    'an unknown room throws SeenByRoomNotFoundException',
    () => harness.unknownRoomThrows(),
  );
  test(
    'no active client throws SeenByRoomNotFoundException',
    () => harness.noActiveClientThrows(),
  );
}
