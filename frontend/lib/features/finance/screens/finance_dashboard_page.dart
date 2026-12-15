import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';
import 'resident_finance_dashboard.dart';

class FinanceDashboardPage extends StatelessWidget {
  const FinanceDashboardPage({
    super.key,
    required this.repository,
    required this.membership,
    required this.user,
    required this.onRefresh,
    this.onNavigate,
    this.onMakePayment,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final AuthUser user;
  final VoidCallback onRefresh;
  final ValueChanged<int>? onNavigate;
  final VoidCallback? onMakePayment;

  @override
  Widget build(BuildContext context) {
    if (membership.role == 'resident') {
      return ResidentFinanceDashboard(
        repository: repository,
        membership: membership,
        user: user,
        onNavigate: onNavigate ?? (_) {},
        onMakePayment: onMakePayment ?? () => onNavigate?.call(1),
      );
    }
    return FutureBuilder<FinanceDashboard>(
      key: ValueKey(
        '${membership.id}:${membership.societyId}:${membership.role}',
      ),
      future: repository.getDashboard(
        membership.societyId,
        role: membership.role,
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const FinanceLoadingState();
        }
        if (snapshot.hasError) {
          return FinanceErrorState(error: snapshot.error!, onRetry: onRefresh);
        }
        final dashboard = snapshot.data!;
        if (dashboard.role != membership.role) {
          return FinanceErrorState(
            error: FormatException(
              'The server returned ${dashboard.role} data for the ${membership.role} dashboard.',
            ),
            onRetry: onRefresh,
          );
        }
        final metrics = [
          FinanceMetricCard(
            label: 'Total flats',
            value: '${dashboard.flatCount}',
            icon: Icons.apartment_outlined,
          ),
          if (dashboard.shopCount > 0 || dashboard.shopSummary != null)
            FinanceMetricCard(
              label: 'Total shops',
              value: '${dashboard.activeShopCount} / ${dashboard.shopCount}',
              icon: Icons.storefront_outlined,
            ),
          FinanceMetricCard(
            label: 'Total billed',
            value: financeMoney(dashboard.billedAmount),
            icon: Icons.receipt_long_outlined,
          ),
          FinanceMetricCard(
            label: 'Collected',
            value: financeMoney(dashboard.collectedAmount),
            icon: Icons.payments_outlined,
            color: AppColors.success,
          ),
          FinanceMetricCard(
            label: 'Pending dues',
            value: financeMoney(dashboard.outstandingAmount),
            icon: Icons.pending_actions_outlined,
            color: AppColors.blue,
          ),
          FinanceMetricCard(
            label: 'Overdue amount',
            value: financeMoney(dashboard.overdueAmount),
            icon: Icons.warning_amber_outlined,
            color: AppColors.error,
          ),
          FinanceMetricCard(
            label: 'Awaiting verification',
            value:
                '${dashboard.pendingVerificationCount} · ${financeMoney(dashboard.pendingVerificationAmount)}',
            icon: Icons.fact_check_outlined,
            color: AppColors.blue,
          ),
        ];
        return RefreshIndicator(
          onRefresh: () async => onRefresh(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            children: [
              Text(
                'Hello, ${user.fullName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 6),
              Text(
                '${_roleName(membership.role)} overview · ${membership.societyName}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth < 360 ? 1 : 2;
                  final width =
                      (constraints.maxWidth - ((columns - 1) * 12)) / columns;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final metric in metrics)
                        SizedBox(width: width, child: metric),
                    ],
                  );
                },
              ),
              if (dashboard.residentialSummary != null ||
                  dashboard.shopSummary != null) ...[
                const SizedBox(height: 24),
                const _DashboardSectionTitle(
                  title: 'Residential vs Shop collections',
                  subtitle:
                      'Residential and commercial shop collections alongside the combined society total',
                ),
                const SizedBox(height: 10),
                _CollectionSplitSection(
                  residential: dashboard.residentialSummary,
                  shop: dashboard.shopSummary,
                  combined: dashboard.combinedSummary,
                  fallbackCollected: dashboard.collectedAmount,
                  fallbackOutstanding: dashboard.outstandingAmount,
                  fallbackBilled: dashboard.billedAmount,
                ),
              ],
              if (membership.role == 'secretary') ...[
                const SizedBox(height: 24),
                const _DashboardSectionTitle(
                  title: 'Flat payment overview',
                  subtitle:
                      'Counts are based on distinct flats with issued bills',
                ),
                const SizedBox(height: 10),
                if (dashboard.flatCompliance == null)
                  const FinanceEmptyState(
                    title: 'Flat compliance unavailable',
                    message:
                        'The backend did not return distinct flat payment counts.',
                    icon: Icons.apartment_outlined,
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth < 360 ? 1 : 2;
                      final width =
                          (constraints.maxWidth - ((columns - 1) * 12)) /
                          columns;
                      final summary = dashboard.flatCompliance!;
                      final cards = [
                        FinanceMetricCard(
                          label: 'Flats billed',
                          value: '${summary.billedFlats}',
                          icon: Icons.receipt_long_outlined,
                        ),
                        FinanceMetricCard(
                          label: 'All bills settled',
                          value: '${summary.fullyPaidFlats}',
                          icon: Icons.verified_outlined,
                          color: AppColors.success,
                        ),
                        FinanceMetricCard(
                          label: 'Flats with dues',
                          value: '${summary.flatsWithOutstanding}',
                          icon: Icons.pending_actions_outlined,
                          color: AppColors.blue,
                        ),
                        FinanceMetricCard(
                          label: 'Overdue flats',
                          value: '${summary.overdueFlats}',
                          icon: Icons.warning_amber_outlined,
                          color: AppColors.error,
                        ),
                      ];
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final card in cards)
                            SizedBox(width: width, child: card),
                        ],
                      );
                    },
                  ),
                if (dashboard.shopCompliance != null) ...[
                  const SizedBox(height: 24),
                  const _DashboardSectionTitle(
                    title: 'Shop payment overview',
                    subtitle:
                        'Counts are based on distinct commercial shops with issued bills',
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth < 360 ? 1 : 2;
                      final width =
                          (constraints.maxWidth - ((columns - 1) * 12)) /
                          columns;
                      final summary = dashboard.shopCompliance!;
                      final cards = [
                        FinanceMetricCard(
                          label: 'Shops billed',
                          value: '${summary.billedShops}',
                          icon: Icons.storefront_outlined,
                        ),
                        FinanceMetricCard(
                          label: 'Shops settled',
                          value: '${summary.fullyPaidShops}',
                          icon: Icons.verified_outlined,
                          color: AppColors.success,
                        ),
                        FinanceMetricCard(
                          label: 'Shops with dues',
                          value: '${summary.shopsWithOutstanding}',
                          icon: Icons.pending_actions_outlined,
                          color: AppColors.blue,
                        ),
                        FinanceMetricCard(
                          label: 'Overdue shops',
                          value: '${summary.overdueShops}',
                          icon: Icons.warning_amber_outlined,
                          color: AppColors.error,
                        ),
                      ];
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final card in cards)
                            SizedBox(width: width, child: card),
                        ],
                      );
                    },
                  ),
                ],
              ],
              const SizedBox(height: 24),
              _DashboardSectionTitle(
                title: membership.role == 'treasurer'
                    ? 'Recent transactions'
                    : 'Recent financial activity',
                subtitle: 'Latest payment records for this society',
                actionLabel: membership.role == 'treasurer'
                    ? 'Verify payments'
                    : 'View activity',
                onAction: onNavigate == null
                    ? null
                    : () => onNavigate!(membership.role == 'treasurer' ? 3 : 3),
              ),
              const SizedBox(height: 10),
              if (dashboard.recentPayments.isEmpty)
                const FinanceEmptyState(
                  title: 'No financial activity yet',
                  message: 'Society payment records will appear here.',
                  icon: Icons.payments_outlined,
                )
              else
                _DashboardTransactions(payments: dashboard.recentPayments),
              const SizedBox(height: 24),
              _DashboardSectionTitle(
                title: membership.role == 'treasurer'
                    ? 'Treasurer actions'
                    : 'Governance and monitoring',
                subtitle: 'Open an existing society workspace',
              ),
              const SizedBox(height: 10),
              _DashboardActions(role: membership.role, onNavigate: onNavigate),
              if (dashboard.billCount == 0) ...[
                const SizedBox(height: 24),
                const FinanceEmptyState(
                  title: 'No bills generated',
                  message:
                      'Configure the society rates, then generate the first billing cycle.',
                  icon: Icons.receipt_long_outlined,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _DashboardSectionTitle extends StatelessWidget {
  const _DashboardSectionTitle({
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(
                subtitle!,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
      if (actionLabel != null)
        TextButton(onPressed: onAction, child: Text(actionLabel!)),
    ],
  );
}

class _DashboardTransactions extends StatelessWidget {
  const _DashboardTransactions({required this.payments});

  final List<FinancePayment> payments;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final payment in payments)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: payment.status == 'completed'
                  ? AppColors.successSoft
                  : AppColors.blueSoft,
              child: Icon(
                payment.status == 'completed'
                    ? Icons.check_rounded
                    : Icons.payments_outlined,
                color: payment.status == 'completed'
                    ? AppColors.success
                    : AppColors.blue,
              ),
            ),
            title: Text(
              payment.billNumber ?? 'Bill payment',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                if (payment.isShopPayment)
                  '${payment.unitDisplayLabel} · Commercial'
                else if (payment.wing != null || payment.flatNumber != null)
                  'Flat ${payment.wing == null ? '' : '${payment.wing}-'}${payment.flatNumber ?? ''}',
                '${_dateLabel(payment.createdAt)} · ${_paymentMethodLabel(payment)}',
                if (payment.transactionReference?.isNotEmpty == true)
                  'Ref ${payment.transactionReference}',
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  financeMoney(payment.amount),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                FinanceStatusBadge(status: payment.status),
              ],
            ),
          ),
        ),
    ],
  );
}

class _DashboardActions extends StatelessWidget {
  const _DashboardActions({required this.role, required this.onNavigate});

  final String role;
  final ValueChanged<int>? onNavigate;

  @override
  Widget build(BuildContext context) {
    final actions = role == 'treasurer'
        ? const [
            (Icons.fact_check_outlined, 'Payment verification', 3),
            (Icons.receipt_long_outlined, 'Manage bills', 2),
            (Icons.apartment_outlined, 'Review flats', 1),
            (Icons.tune_outlined, 'Maintenance rates', 4),
          ]
        : const [
            (Icons.apartment_outlined, 'Monitor flats', 1),
            (Icons.receipt_long_outlined, 'Review bills', 2),
            (Icons.bar_chart_outlined, 'Financial activity', 3),
            (Icons.tune_outlined, 'Maintenance rates', 4),
          ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (icon, label, index) in actions)
              SizedBox(
                width: width,
                child: Card(
                  margin: EdgeInsets.zero,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: onNavigate == null ? null : () => onNavigate!(index),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(icon, color: AppColors.blue, size: 20),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

String _dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

String _paymentMethodLabel(FinancePayment payment) =>
    (payment.offlineMode ?? payment.paymentMethod)
        .replaceAll('_', ' ')
        .toUpperCase();

String _roleName(String role) =>
    role.isEmpty ? role : '${role[0].toUpperCase()}${role.substring(1)}';

class _CollectionSplitSection extends StatelessWidget {
  const _CollectionSplitSection({
    this.residential,
    this.shop,
    this.combined,
    required this.fallbackCollected,
    required this.fallbackOutstanding,
    required this.fallbackBilled,
  });

  final FinanceUnitDashboardSummary? residential;
  final FinanceUnitDashboardSummary? shop;
  final FinanceUnitDashboardSummary? combined;
  final double fallbackCollected;
  final double fallbackOutstanding;
  final double fallbackBilled;

  @override
  Widget build(BuildContext context) {
    final res = residential;
    final shp = shop;
    final tot = combined;
    return Column(
      children: [
        if (res != null)
          _UnitSplitCard(
            title: 'Residential (Flats)',
            icon: Icons.apartment_outlined,
            collected: res.collectedAmount,
            billed: res.billedAmount,
            outstanding: res.outstandingAmount,
            pendingCount: res.pendingVerificationCount,
          ),
        if (shp != null) ...[
          const SizedBox(height: 10),
          _UnitSplitCard(
            title: 'Commercial (Shops)',
            icon: Icons.storefront_outlined,
            collected: shp.collectedAmount,
            billed: shp.billedAmount,
            outstanding: shp.outstandingAmount,
            pendingCount: shp.pendingVerificationCount,
          ),
        ],
        const SizedBox(height: 10),
        _UnitSplitCard(
          title: 'Combined Society Total',
          icon: Icons.account_balance_outlined,
          collected: tot?.collectedAmount ?? fallbackCollected,
          billed: tot?.billedAmount ?? fallbackBilled,
          outstanding: tot?.outstandingAmount ?? fallbackOutstanding,
          pendingCount: tot?.pendingVerificationCount ?? 0,
          highlighted: true,
        ),
      ],
    );
  }
}

class _UnitSplitCard extends StatelessWidget {
  const _UnitSplitCard({
    required this.title,
    required this.icon,
    required this.collected,
    required this.billed,
    required this.outstanding,
    required this.pendingCount,
    this.highlighted = false,
  });

  final String title;
  final IconData icon;
  final double collected;
  final double billed;
  final double outstanding;
  final int pendingCount;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: highlighted ? AppColors.blueSoft : AppColors.surface,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColors.navy, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
              ),
              if (pendingCount > 0)
                Text(
                  '$pendingCount pending',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.blue,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _SplitFigure(
                  label: 'Collected',
                  value: financeMoney(collected),
                  color: AppColors.success,
                ),
              ),
              Expanded(
                child: _SplitFigure(
                  label: 'Pending Dues',
                  value: financeMoney(outstanding),
                  color: AppColors.blue,
                ),
              ),
              Expanded(
                child: _SplitFigure(
                  label: 'Billed',
                  value: financeMoney(billed),
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _SplitFigure extends StatelessWidget {
  const _SplitFigure({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
      ),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          value,
          style: TextStyle(fontWeight: FontWeight.w700, color: color),
        ),
      ),
    ],
  );
}
