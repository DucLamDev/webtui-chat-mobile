import 'package:flutter/material.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/result/result.dart';
import '../../../../design_system/components/webtui_avatar.dart';
import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/components/webtui_states.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/message_receipts.dart';
import '../../domain/repositories/message_receipts_repository.dart';
import 'message_cards/card_common.dart';

/// Mở bảng "Ai đã xem / đã nhận" của một tin mình gửi.
Future<void> showMessageReceiptsSheet(
  BuildContext context, {
  required MessageReceiptsRepository repository,
  required String workspaceId,
  required String channelId,
  required String messageId,
  required DateTime sentAt,
}) {
  return showWebTuiSheet<void>(
    context: context,
    builder: (context) => MessageReceiptsSheet(
      repository: repository,
      workspaceId: workspaceId,
      channelId: channelId,
      messageId: messageId,
      sentAt: sentAt,
    ),
  );
}

enum _Phase { loading, loaded, unsupported, deleted, noAccess, error }

/// Ba nhóm Đã xem / Đã nhận / Chưa nhận kèm số người; đang tải, lỗi có Thử lại.
class MessageReceiptsSheet extends StatefulWidget {
  const MessageReceiptsSheet({
    required this.repository,
    required this.workspaceId,
    required this.channelId,
    required this.messageId,
    required this.sentAt,
    super.key,
  });

  final MessageReceiptsRepository repository;
  final String workspaceId;
  final String channelId;
  final String messageId;
  final DateTime sentAt;

  @override
  State<MessageReceiptsSheet> createState() => _MessageReceiptsSheetState();
}

class _MessageReceiptsSheetState extends State<MessageReceiptsSheet> {
  _Phase _phase = _Phase.loading;
  MessageReceipts? _data;
  String _error = '';
  // Chỉ nhận kết quả của lượt tải mới nhất (bấm Thử lại nhanh không lẫn kết quả).
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() => _phase = _Phase.loading);
    final result = await widget.repository.load(
      workspaceId: widget.workspaceId,
      channelId: widget.channelId,
      messageId: widget.messageId,
    );
    if (!mounted || request != _request) return;
    switch (result) {
      case Success<MessageReceipts>(value: final data):
        setState(() {
          _data = data;
          _phase = _Phase.loaded;
        });
      case FailureResult<MessageReceipts>(failure: final failure):
        setState(() {
          _phase = _receiptsFailurePhase(failure);
          _error = failure.message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.8;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WebTuiSheetHeader(
            title: tr('Chi tiết tin nhắn', 'Message details'),
            subtitle: tr(
              'Gửi lúc ${formatCardDateTime(widget.sentAt)}',
              'Sent ${formatCardDateTime(widget.sentAt)}',
            ),
          ),
          Flexible(child: _body()),
        ],
      ),
    );
  }

  Widget _notice(Key key, IconData icon, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: WebTuiSpacing.xl),
      child: WebTuiEmptyState(
        key: key,
        icon: icon,
        title: title,
        message: tr(
          'Không xem được ai đã nhận / đã xem tin này nữa.',
          'Delivery and read details are no longer available.',
        ),
      ),
    );
  }

  Widget _body() {
    switch (_phase) {
      case _Phase.loading:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: WebTuiSpacing.xxl),
          child: WebTuiLoadingState(),
        );
      case _Phase.unsupported:
        return Padding(
          padding: const EdgeInsets.only(bottom: WebTuiSpacing.xl),
          child: WebTuiEmptyState(
            key: const Key('receipts-unsupported'),
            icon: Icons.cloud_off_rounded,
            title: tr('Máy chủ chưa hỗ trợ', 'Not supported by the server'),
            message: tr(
              'Máy chủ của bạn chưa có tính năng xem ai đã xem tin. Hãy nhờ quản trị cập nhật.',
              'Your server doesn\'t support seeing who read a message yet. Ask an admin to update it.',
            ),
          ),
        );
      case _Phase.deleted:
        return _notice(
          const Key('receipts-deleted'),
          Icons.delete_outline_rounded,
          tr('Tin này đã bị xoá.', 'This message was deleted.'),
        );
      case _Phase.noAccess:
        return _notice(
          const Key('receipts-no-access'),
          Icons.lock_outline_rounded,
          tr(
            'Bạn không còn trong cuộc trò chuyện này.',
            'You are no longer in this conversation.',
          ),
        );
      case _Phase.error:
        return Padding(
          padding: const EdgeInsets.only(bottom: WebTuiSpacing.xl),
          child: WebTuiErrorState(
            key: const Key('receipts-error'),
            title: tr('Không tải được danh sách', 'Couldn\'t load the list'),
            message: _error.isEmpty
                ? tr('Thử lại sau ít phút.', 'Try again in a few minutes.')
                : _error,
            onRetry: _load,
          ),
        );
      case _Phase.loaded:
        final data = _data!;
        if (data.total == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: WebTuiSpacing.xl),
            child: WebTuiEmptyState(
              key: const Key('receipts-empty'),
              icon: Icons.group_outlined,
              title: tr('Chưa có ai khác', 'No one else yet'),
              message: tr(
                'Cuộc trò chuyện này chưa có người nào khác nhận tin.',
                'No one else in this conversation can receive this message.',
              ),
            ),
          );
        }
        return ListView(
          key: const Key('receipts-list'),
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: WebTuiSpacing.xl),
          children: [
            _group(
              'seen',
              tr('Đã xem', 'Seen'),
              data.seen,
              tr('Chưa ai xem.', 'No one has seen it yet.'),
            ),
            _group(
              'delivered',
              tr('Đã nhận', 'Delivered'),
              data.delivered,
              tr('Không có ai chỉ mới nhận.', 'No one has only received it.'),
            ),
            _group(
              'pending',
              tr('Chưa nhận', 'Not delivered'),
              data.pending,
              '',
            ),
          ],
        );
    }
  }

  Widget _group(
    String id,
    String title,
    List<ReceiptPerson> people,
    String emptyText,
  ) {
    // Nhóm "Chưa nhận" rỗng là tin tốt: không cần dòng giải thích.
    if (people.isEmpty && emptyText.isEmpty) return const SizedBox.shrink();
    final colors = WebTuiColors.of(context);
    return Column(
      key: Key('receipts-group-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            WebTuiSpacing.xl,
            WebTuiSpacing.md,
            WebTuiSpacing.xl,
            WebTuiSpacing.xs,
          ),
          child: Text(
            '$title (${people.length})',
            style: WebTuiTypography.labelSmall.copyWith(
              color: colors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (people.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: WebTuiSpacing.xl,
              vertical: WebTuiSpacing.xs,
            ),
            child: Text(
              emptyText,
              style: WebTuiTypography.bodySmall.copyWith(
                color: colors.textMuted,
              ),
            ),
          )
        else
          for (final person in people)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: WebTuiSpacing.xl,
                  vertical: WebTuiSpacing.xs,
                ),
                child: Row(
                  children: [
                    WebTuiAvatar(
                      label: person.name,
                      imageUrl: person.avatarUrl,
                      gender: WebTuiAvatarGender.neutral,
                      size: 36,
                    ),
                    const SizedBox(width: WebTuiSpacing.md),
                    Expanded(
                      child: Text(
                        person.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: WebTuiTypography.bodyMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

/// Lỗi tải danh sách → màn báo: tin đã xoá, không còn trong cuộc trò chuyện,
/// máy chủ chưa hỗ trợ (404 không mã: máy chủ cũ chưa có đường dẫn; 503 chưa
/// bật) — ba trường hợp này Thử lại vô ích nên không có nút; còn lại báo lỗi
/// kèm Thử lại.
_Phase _receiptsFailurePhase(Failure failure) {
  if (failure.hasCode('MESSAGE_NOT_FOUND')) return _Phase.deleted;
  if (failure.hasCode('CHANNEL_NOT_FOUND') ||
      failure.kind == FailureKind.forbidden) {
    return _Phase.noAccess;
  }
  if (failure.hasCode('MESSAGE_RECEIPTS_UNAVAILABLE') ||
      (failure.kind == FailureKind.notFound &&
          (failure.code?.trim().isEmpty ?? true))) {
    return _Phase.unsupported;
  }
  return _Phase.error;
}
