import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/result/result.dart';
import '../../../announcements/presentation/controllers/announcement_providers.dart'
    show PagedController, PagedState;
import '../../application/invoice_text.dart';
import '../../domain/entities/invoice.dart';
import '../../domain/repositories/invoice_repository.dart';

/// Máy chủ có Sổ hoá đơn (`capabilities.invoices`); thiếu cờ thì ẩn ô và
/// không gọi API.
final invoicesEnabledProvider = Provider<bool>((ref) {
  return ref.watch(activeServerDiscoveryProvider)?.capabilities.invoices ==
      true;
});

/// Tăng khi vừa làm xong một việc hoặc có mạng lại: quyền, danh sách, số đếm
/// tải lại.
final invoiceRefreshTickProvider = StateProvider<int>((ref) => 0);

void bumpInvoices(T Function<T>(ProviderListenable<T>) read) {
  final tick = read(invoiceRefreshTickProvider.notifier);
  tick.state = tick.state + 1;
}

T invoiceUnwrap<T>(Result<T> result) => result.when(
  success: (value) => value,
  failure: (failure) => throw FailureException(failure),
);

/// Lần tải quyền trước bị lỗi (mất mạng) thì hỏi lại khi màn làm mới, không thì
/// các nút theo quyền không bao giờ hiện lên. Đang có thì giữ.
void retryInvoiceOptions(WidgetRef ref, String workspaceId) {
  final provider = invoiceOptionsProvider(workspaceId);
  if (ref.read(provider).hasError) ref.invalidate(provider);
}

/// Quyền, công ty, người gửi. Lỗi (403 / 404...) thì ô Sổ hoá đơn ẩn.
final invoiceOptionsProvider = FutureProvider.autoDispose
    .family<InvoiceOptions, String>((ref, workspaceId) async {
      ref.watch(invoiceRefreshTickProvider);
      return invoiceUnwrap(
        await ref.watch(invoiceRepositoryProvider).options(workspaceId),
      );
    });

typedef InvoiceListKey = ({String workspaceId, InvoiceFilter filter});

/// Số đếm theo bộ lọc đang chọn (không theo nhóm).
final invoiceSummaryProvider = FutureProvider.autoDispose
    .family<InvoiceSummary, InvoiceListKey>((ref, key) async {
      ref.watch(invoiceRefreshTickProvider);
      return invoiceUnwrap(
        await ref
            .watch(invoiceRepositoryProvider)
            .summary(workspaceId: key.workspaceId, filter: key.filter),
      );
    });

/// Số trên ô Sổ hoá đơn: chỉ người quản lý, là số đang chờ kế toán.
final invoiceBadgeProvider = Provider.autoDispose.family<int, String>((
  ref,
  workspaceId,
) {
  final options = ref.watch(invoiceOptionsProvider(workspaceId)).valueOrNull;
  if (options?.access.manage != true) return 0;
  return ref
          .watch(
            invoiceSummaryProvider((
              workspaceId: workspaceId,
              filter: const InvoiceFilter(),
            )),
          )
          .valueOrNull
          ?.waitingForAccountant ??
      0;
});

final invoiceListProvider = StateNotifierProvider.autoDispose
    .family<
      PagedController<InvoiceItem>,
      PagedState<InvoiceItem>,
      InvoiceListKey
    >((ref, key) {
      final repository = ref.watch(invoiceRepositoryProvider);
      final controller = PagedController<InvoiceItem>(
        (cursor) async {
          final result = await repository.list(
            workspaceId: key.workspaceId,
            filter: key.filter,
            cursor: cursor,
          );
          return result.when(
            success: (page) =>
                Success((items: page.items, nextCursor: page.nextCursor)),
            failure: (failure) => FailureResult(failure),
          );
        },
        (item) => item.id,
        errorText: invoiceFailureText,
      );
      ref.listen<int>(invoiceRefreshTickProvider, (_, _) {
        unawaited(controller.reload());
      });
      return controller;
    });

typedef InvoiceKey = ({String workspaceId, String invoiceId});

final class InvoiceDetailState {
  const InvoiceDetailState({this.detail, this.failure});

  final InvoiceDetail? detail;

  /// Lỗi khi chưa có gì để hiện, hoặc không còn được xem hoá đơn.
  final Failure? failure;

  bool get loading => detail == null && failure == null;
}

/// Một hoá đơn và các việc trên nó. Mỗi việc trả `null` khi xong, hoặc lỗi
/// máy chủ để màn tự hiện đúng chỗ.
class InvoiceDetailController extends StateNotifier<InvoiceDetailState> {
  InvoiceDetailController(this._ref, this.key)
    : super(const InvoiceDetailState()) {
    unawaited(reload());
  }

  final Ref _ref;
  final InvoiceKey key;
  int _generation = 0;

  Future<void> reload() async {
    final mine = ++_generation;
    if (state.failure != null) state = const InvoiceDetailState();
    final result = await _ref
        .read(invoiceRepositoryProvider)
        .get(workspaceId: key.workspaceId, invoiceId: key.invoiceId);
    if (!mounted || mine != _generation) return;
    result.when(
      success: (detail) => state = InvoiceDetailState(detail: detail),
      failure: (failure) {
        // Làm mới lỗi mạng: giữ bản đang xem.
        final gone =
            failure.kind == FailureKind.forbidden ||
            failure.kind == FailureKind.notFound;
        if (state.detail == null || gone) {
          state = InvoiceDetailState(failure: failure);
        }
      },
    );
  }

  Future<Failure?> setNote(String note) => _run(
    (repository) => repository.setNote(
      workspaceId: key.workspaceId,
      invoiceId: key.invoiceId,
      note: note,
    ),
  );

  Future<Failure?> rerun() => _run(
    (repository) => repository.rerun(
      workspaceId: key.workspaceId,
      invoiceId: key.invoiceId,
    ),
  );

  Future<Failure?> cancel(String reason) => _run(
    (repository) => repository.cancel(
      workspaceId: key.workspaceId,
      invoiceId: key.invoiceId,
      reason: reason,
    ),
  );

  Future<Failure?> resolve(InvoiceDecision decision) => _run(
    (repository) => repository.resolve(
      workspaceId: key.workspaceId,
      invoiceId: key.invoiceId,
      decision: decision,
    ),
  );

  Future<Failure?> _run(
    Future<Result<InvoiceDetail>> Function(InvoiceRepository repository) action,
  ) async {
    final tick = _ref.read(invoiceRefreshTickProvider.notifier);
    final result = await action(_ref.read(invoiceRepositoryProvider));
    final detail = result.valueOrNull;
    // Rời màn lúc đang gửi thì danh sách và số đếm vẫn phải tải lại.
    if (detail != null && tick.mounted) tick.state++;
    if (!mounted) return result.failureOrNull;
    if (detail == null) {
      final failure = result.failureOrNull!;
      // Hoá đơn này hay yêu cầu liên quan vừa đổi: tải lại để thấy bản mới.
      if (failure.kind == FailureKind.conflict) unawaited(reload());
      return failure;
    }
    _generation++;
    state = InvoiceDetailState(detail: detail);
    return null;
  }
}

final invoiceDetailProvider = StateNotifierProvider.autoDispose
    .family<InvoiceDetailController, InvoiceDetailState, InvoiceKey>(
      InvoiceDetailController.new,
    );

typedef InvoiceFileKey = ({
  String workspaceId,
  String invoiceId,
  String fileId,
});

/// Nội dung một tệp ảnh (tải kèm đăng nhập) để hiện ảnh nhỏ / xem to.
final invoiceImageProvider = FutureProvider.autoDispose
    .family<Uint8List, InvoiceFileKey>((ref, key) async {
      final bytes = invoiceUnwrap(
        await ref
            .watch(invoiceRepositoryProvider)
            .file(
              workspaceId: key.workspaceId,
              invoiceId: key.invoiceId,
              fileId: key.fileId,
            ),
      );
      return Uint8List.fromList(bytes);
    });
