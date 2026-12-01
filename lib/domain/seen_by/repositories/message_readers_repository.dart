import 'package:twake_chat/domain/seen_by/entities/message_reader.dart';
import 'package:twake_chat/domain/seen_by/entities/seen_by_message.dart';

abstract interface class MessageReadersRepository {
  Future<List<MessageReader>> readersOf(SeenByMessage message);
}
