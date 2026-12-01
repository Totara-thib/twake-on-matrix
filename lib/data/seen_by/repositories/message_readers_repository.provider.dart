import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:twake_chat/data/seen_by/repositories/message_readers_repository_impl.dart';
import 'package:twake_chat/domain/seen_by/policy/message_readers_policy.dart';
import 'package:twake_chat/domain/seen_by/repositories/message_readers_repository.dart';
import 'package:twake_chat/providers/active_matrix_client_provider.dart';

part 'message_readers_repository.provider.g.dart';

@riverpod
MessageReadersRepository messageReadersRepository(Ref ref) =>
    MessageReadersRepositoryImpl(
      ref.watch(activeMatrixClientProvider),
      const MessageReadersPolicy(),
    );
