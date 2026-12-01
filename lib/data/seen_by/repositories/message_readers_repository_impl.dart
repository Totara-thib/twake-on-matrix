import 'package:matrix/matrix.dart';
import 'package:twake_chat/domain/seen_by/entities/message_reader.dart';
import 'package:twake_chat/domain/seen_by/entities/read_receipt.dart';
import 'package:twake_chat/domain/seen_by/entities/seen_by_message.dart';
import 'package:twake_chat/domain/seen_by/exceptions/seen_by_exception.dart';
import 'package:twake_chat/domain/seen_by/policy/message_readers_policy.dart';
import 'package:twake_chat/domain/seen_by/repositories/message_readers_repository.dart';

class MessageReadersRepositoryImpl implements MessageReadersRepository {
  MessageReadersRepositoryImpl(this._client, this._policy);

  final Client? _client;

  final MessageReadersPolicy _policy;

  @override
  Future<List<MessageReader>> readersOf(SeenByMessage message) async {
    final client = _client;
    final room = client?.getRoomById(message.roomId);
    if (client == null || room == null) {
      throw SeenByRoomNotFoundException(message.roomId);
    }
    final receiptsInScope = _receiptsInScope(room, message.threadRootId);
    final readers = _policy.readersOf(
      eventId: message.eventId,
      eventIdsNewestFirst: await _eventIdsNewestFirst(client, room),
      receiptsInScope: receiptsInScope,
      excludedUserIds: _excludedUserIds(
        client,
        room,
        message.senderId,
        receiptsInScope,
      ),
    );
    return [for (final receipt in readers) _toReader(room, receipt)];
  }

  List<ReadReceipt> _receiptsInScope(Room room, String? threadRootId) {
    final receiptState = room.receiptState;
    final threadTimeline = threadRootId == null
        ? receiptState.mainThread
        : receiptState.byThread[threadRootId];
    return [
      ..._receiptsOf(receiptState.global),
      if (threadTimeline != null) ..._receiptsOf(threadTimeline),
    ];
  }

  Iterable<ReadReceipt> _receiptsOf(LatestReceiptStateForTimeline timeline) =>
      timeline.otherUsers.entries.map(
        (entry) => ReadReceipt(
          userId: entry.key,
          eventId: entry.value.eventId,
          readAt: entry.value.timestamp,
        ),
      );

  Set<String> _excludedUserIds(
    Client client,
    Room room,
    String senderId,
    List<ReadReceipt> receiptsInScope,
  ) => {
    ?client.userID,
    senderId,
    ...client.ignoredUsers,
    for (final receipt in receiptsInScope)
      if (_isNoLongerMember(room, receipt.userId)) receipt.userId,
  };

  bool _isNoLongerMember(Room room, String userId) {
    final membership = room
        .getState(EventTypes.RoomMember, userId)
        ?.content['membership'];
    return membership == 'leave' || membership == 'ban';
  }

  Future<List<String>> _eventIdsNewestFirst(Client client, Room room) async {
    try {
      return await client.database.getEventIdList(room);
    } on Exception catch (e) {
      Logs().w('MessageReadersRepositoryImpl: event order unavailable', e);
      return const [];
    }
  }

  MessageReader _toReader(Room room, ReadReceipt receipt) {
    final user = room.unsafeGetUserFromMemoryOrFallback(receipt.userId);
    return MessageReader(
      userId: receipt.userId,
      displayName: user.calcDisplayname(),
      avatarUri: user.avatarUrl,
      readAt: receipt.readAt,
    );
  }
}
