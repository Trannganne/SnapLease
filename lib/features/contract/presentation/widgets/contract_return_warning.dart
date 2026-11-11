import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../../../../core/widgets/app_text.dart';
import '../../domain/models/contract_return_deadline.dart';
import '../bloc/contract_return_deadline_cubit.dart';

class ContractReturnWarning extends StatelessWidget {
  final ContractReturnDeadline deadline;
  final String branchName;
  const ContractReturnWarning({
    super.key,
    required this.deadline,
    required this.branchName,
  });

  @override
  Widget build(BuildContext context) => BlocProvider(
    key: ObjectKey(deadline),
    create: (_) => ContractReturnDeadlineCubit(deadline),
    child: _WarningBody(deadline: deadline, branchName: branchName),
  );
}

class _WarningBody extends StatefulWidget {
  final ContractReturnDeadline deadline;
  final String branchName;
  const _WarningBody({required this.deadline, required this.branchName});
  @override
  State<_WarningBody> createState() => _WarningBodyState();
}

class _WarningBodyState extends State<_WarningBody>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      context.read<ContractReturnDeadlineCubit>().refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<ContractReturnDeadlineCubit, ReturnDeadlineWarning>(
    builder: (context, warning) {
      if (warning == ReturnDeadlineWarning.none) return const SizedBox.shrink();
      final overdue = warning == ReturnDeadlineWarning.overdue;
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final isDark = theme.brightness == Brightness.dark;
      final color =
          overdue
              ? isDark
                  ? const Color(0xFFFCA5A5)
                  : const Color(0xFFB91C1C)
              : isDark
              ? const Color(0xFFFDBA74)
              : const Color(0xFFC2410C);
      final branch =
          widget.branchName.trim().isEmpty
              ? 'chi nhánh đã thuê'
              : widget.branchName;
      return Semantics(
        container: true,
        child: Container(
          key: ValueKey('return-warning-${widget.deadline.contractId}'),
          width: double.infinity,
          padding:
              overdue
                  ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12)
                  : const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color:
                overdue
                    ? isDark
                        ? const Color(0xFF261B1D)
                        : const Color(0xFFFFF5F5)
                    : isDark
                    ? const Color(0xFF2B211A)
                    : const Color(0xFFFFF7ED),
            border: Border.all(
              color:
                  overdue
                      ? isDark
                          ? const Color(0xFF65343A)
                          : const Color(0xFFFECACA)
                      : isDark
                      ? const Color(0xFF75452B)
                      : const Color(0xFFFED7AA),
            ),
            borderRadius: BorderRadius.circular(overdue ? 16 : 12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                overdue
                    ? Icons.warning_amber_rounded
                    : Icons.warning_amber_outlined,
                color: color,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      overdue ? 'Quá hạn trả thiết bị' : 'Sắp đến hạn trả',
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                    SizedBox(height: overdue ? 6 : 4),
                    AppText(
                      'Hạn trả: ${DateFormat('HH:mm dd/MM/yyyy').format(widget.deadline.vietnamDue)} (giờ Việt Nam)',
                      fontSize: 13,
                      color: overdue ? color : null,
                      fontWeight: FontWeight.w600,
                    ),
                    SizedBox(height: overdue ? 6 : 4),
                    AppText(
                      'Vui lòng mang thiết bị đến $branch để nhân viên xác nhận nhận trả.',
                      fontSize: 13,
                      color:
                          overdue
                              ? isDark
                                  ? colors.onSurface
                                  : const Color(0xFF334155)
                              : colors.onSurfaceVariant,
                    ),
                    if (overdue) ...[
                      const SizedBox(height: 8),
                      AppText(
                        'Có thể phát sinh phí trả trễ theo chính sách. Số tiền được xác nhận khi quyết toán.',
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                    if (widget.deadline.pendingExtension) ...[
                      const SizedBox(height: 4),
                      const AppText(
                        'Yêu cầu gia hạn đang chờ xử lý hoặc ký phụ lục chưa làm thay đổi hạn trả.',
                        fontSize: 12,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
