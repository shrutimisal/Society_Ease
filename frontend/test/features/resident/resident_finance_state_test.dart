import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/session_storage.dart';
import 'package:frontend/features/auth/data/auth_models.dart';
import 'package:frontend/features/finance/data/finance_models.dart';
import 'package:frontend/features/finance/data/finance_repository.dart';
import 'package:frontend/features/resident/data/resident_finance_state.dart';

class _NoopSessionStorage implements SessionStorage {
  @override
  Future<void> deleteDashboardSelection() async {}

  @override
  Future<void> deleteMembershipId() async {}

  @override
  Future<void> deleteToken() async {}

  @override
  Future<String?> readDashboardSelection() async => null;

  @override
  Future<String?> readMembershipId() async => null;

  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> writeDashboardSelection(String selection) async {}

  @override
  Future<void> writeMembershipId(String membershipId) async {}

  @override
  Future<void> writeToken(String token) async {}
}

class _FakeFinanceRepository extends FinanceRepository {
  _FakeFinanceRepository()
    : super(apiClient: ApiClient(sessionStorage: _NoopSessionStorage())) {
    dashboardLoader = () async => _dashboard('flat-1', 2500);
    flatLoader = () async => _flat('flat-1');
    shopsLoader = () async => const [];
    billsLoader = () async => _page<FinanceBill>();
    paymentsLoader = () async => _page<FinancePayment>();
    receiptsLoader = () async => _page<FinanceReceipt>();
    verificationLoader = () async =>
        (payment: _payment('payment-1'), receipts: const <FinanceReceipt>[]);
  }

  late Future<FinanceDashboard> Function() dashboardLoader;
  late Future<FinanceFlat> Function() flatLoader;
  late Future<List<FinanceShop>> Function() shopsLoader;
  late Future<FinancePage<FinanceBill>> Function() billsLoader;
  late Future<FinancePage<FinancePayment>> Function() paymentsLoader;
  late Future<FinancePage<FinanceReceipt>> Function() receiptsLoader;
  late Future<({FinancePayment payment, List<FinanceReceipt> receipts})>
  Function()
  verificationLoader;

  int dashboardCalls = 0;

  @override
  Future<FinanceDashboard> getDashboard(
    String societyId, {
    required String role,
  }) {
    dashboardCalls++;
    return dashboardLoader();
  }

  @override
  Future<FinanceFlat> getFlat(
    String societyId,
    String flatId, {
    required String role,
  }) => flatLoader();

  @override
  Future<List<FinanceShop>> listShops(
    String societyId, {
    required String role,
    bool? isActive,
  }) => shopsLoader();

  @override
  Future<FinancePage<FinanceBill>> listBills(
    String societyId, {
    required String role,
    String? flatId,
    String? shopId,
    String? unitType,
    String? status,
    int page = 1,
    int limit = 100,
  }) => billsLoader();

  @override
  Future<FinancePage<FinancePayment>> listPayments(
    String societyId, {
    required String role,
    String? flatId,
    String? shopId,
    String? unitType,
    String? billId,
    String? status,
    int page = 1,
    int limit = 100,
  }) => paymentsLoader();

  @override
  Future<FinancePage<FinanceReceipt>> listReceipts(
    String societyId, {
    required String role,
    String? flatId,
    String? shopId,
    String? unitType,
    String? chargeType,
    int page = 1,
    int limit = 100,
  }) => receiptsLoader();

  @override
  Future<({FinancePayment payment, List<FinanceReceipt> receipts})>
  verifyRazorpayPayment(
    String societyId, {
    required String role,
    required String orderId,
    required String paymentId,
    required String signature,
  }) => verificationLoader();
}

void main() {
  test('summary remains available when receipts fail', () async {
    final repository = _FakeFinanceRepository();
    repository.receiptsLoader = () async {
      throw StateError('Receipts unavailable');
    };
    final controller = ResidentFinanceController(
      repository: repository,
      membership: _membership('flat-1'),
    );
    addTearDown(controller.dispose);

    await controller.refresh();

    expect(controller.dashboard?.outstandingAmount, 2500);
    expect(controller.data, isNotNull);
    expect(controller.receipts, isEmpty);
    expect(controller.receiptsError, isA<StateError>());
    expect(controller.billsError, isNull);
  });

  test('retains existing data while a refresh is in progress', () async {
    final repository = _FakeFinanceRepository();
    final controller = ResidentFinanceController(
      repository: repository,
      membership: _membership('flat-1'),
    );
    addTearDown(controller.dispose);
    await controller.refresh();

    final pending = Completer<FinanceDashboard>();
    repository.dashboardLoader = () => pending.future;
    final refreshing = controller.refresh();
    await Future<void>.delayed(Duration.zero);

    expect(controller.dashboard?.outstandingAmount, 2500);
    expect(controller.data, isNotNull);
    expect(controller.isRefreshing, isTrue);

    pending.complete(_dashboard('flat-1', 1800));
    await refreshing;
    expect(controller.dashboard?.outstandingAmount, 1800);
  });

  test('a superseded refresh cannot overwrite a newer response', () async {
    final repository = _FakeFinanceRepository();
    final controller = ResidentFinanceController(
      repository: repository,
      membership: _membership('flat-1'),
    );
    addTearDown(controller.dispose);

    final oldResponse = Completer<FinanceDashboard>();
    repository.dashboardLoader = () => oldResponse.future;
    final oldRefresh = controller.refresh();
    await Future<void>.delayed(Duration.zero);

    final newResponse = Completer<FinanceDashboard>();
    repository.dashboardLoader = () => newResponse.future;
    final newRefresh = controller.refresh();
    await Future<void>.delayed(Duration.zero);
    newResponse.complete(_dashboard('flat-1', 1200));
    await newRefresh;

    oldResponse.complete(_dashboard('flat-1', 9900));
    await oldRefresh;
    expect(controller.dashboard?.outstandingAmount, 1200);
  });

  test('a new membership scope loads its own flat data', () async {
    final repository = _FakeFinanceRepository();
    repository.dashboardLoader = () async => _dashboard('flat-a', 2200);
    repository.flatLoader = () async => _flat('flat-a');
    final first = ResidentFinanceController(
      repository: repository,
      membership: _membership('flat-a'),
    );
    addTearDown(first.dispose);
    await first.refresh();

    repository.dashboardLoader = () async => _dashboard('flat-b', 3100);
    repository.flatLoader = () async => _flat('flat-b');
    final second = ResidentFinanceController(
      repository: repository,
      membership: _membership('flat-b'),
    );
    addTearDown(second.dispose);
    await second.refresh();

    expect(first.dashboard?.flatId, 'flat-a');
    expect(second.dashboard?.flatId, 'flat-b');
    expect(second.flat?.id, 'flat-b');
    expect(second.dashboard?.outstandingAmount, 3100);
  });

  test(
    'verification can refresh the summary even when an ancillary request fails',
    () async {
      final repository = _FakeFinanceRepository();
      repository.receiptsLoader = () async {
        throw StateError('Receipts unavailable');
      };
      repository.dashboardLoader = () async => _dashboard('flat-1', 0);
      final controller = ResidentFinanceController(
        repository: repository,
        membership: _membership('flat-1'),
      );
      addTearDown(controller.dispose);

      await controller.verifyRazorpayPayment(
        orderId: 'order-1',
        paymentId: 'payment-1',
        signature: 'signature-1',
      );
      await controller.refresh();

      expect(repository.dashboardCalls, 1);
      expect(controller.dashboard?.outstandingAmount, 0);
      expect(controller.receiptsError, isA<StateError>());
    },
  );

  test('paid up to stops at the first unpaid maintenance month', () {
    final summary = ResidentMaintenanceSummary.fromRecords(
      bills: [
        _maintenanceBill('jan', 1, 2027, 'paid'),
        _maintenanceBill('feb', 2, 2027, 'paid'),
        _maintenanceBill('mar', 3, 2027, 'unpaid'),
        _maintenanceBill('apr', 4, 2027, 'paid'),
      ],
    );

    expect(summary.paidUpToBill?.billingPeriod, 'February 2027');
    expect(summary.pendingBill?.billingPeriod, 'March 2027');
  });

  test('pending month is the earliest unpaid month when there are gaps', () {
    final summary = ResidentMaintenanceSummary.fromRecords(
      bills: [
        _maintenanceBill('jan', 1, 2027, 'paid'),
        _maintenanceBill('mar', 3, 2027, 'unpaid'),
        _maintenanceBill('feb', 2, 2027, 'overdue'),
        _maintenanceBill('apr', 4, 2027, 'paid'),
      ],
    );

    expect(summary.paidUpToBill?.billingPeriod, 'January 2027');
    expect(summary.pendingBill?.billingPeriod, 'February 2027');
  });

  test('pending verification prevents a paid month from counting', () {
    final summary = ResidentMaintenanceSummary.fromRecords(
      bills: [
        _maintenanceBill('jan', 1, 2027, 'paid'),
        _maintenanceBill('feb', 2, 2027, 'paid'),
      ],
      payments: [
        _maintenancePayment('pending-payment', 'jan', 'pending_verification'),
      ],
    );

    expect(summary.paidUpToBill, isNull);
    expect(summary.pendingBill?.billingPeriod, 'January 2027');
  });

  test('all paid bills have no pending month and use the latest cycle', () {
    final summary = ResidentMaintenanceSummary.fromRecords(
      bills: [
        _maintenanceBill('feb', 2, 2027, 'paid'),
        _maintenanceBill('jan', 1, 2027, 'paid'),
      ],
    );

    expect(summary.pendingBill, isNull);
    expect(summary.paidUpToBill?.billingPeriod, 'February 2027');
  });
}

SocietyMembership _membership(String flatId) => SocietyMembership(
  id: 'membership-$flatId',
  societyId: 'society-1',
  societyName: 'Test Society',
  role: 'resident',
  roles: const ['resident'],
  status: 'active',
  flatId: flatId,
);

FinanceDashboard _dashboard(String flatId, double outstandingAmount) =>
    FinanceDashboard(
      role: 'resident',
      flatId: flatId,
      flatCount: 0,
      billCount: 1,
      billedAmount: outstandingAmount,
      outstandingAmount: outstandingAmount,
      overdueCount: 0,
      overdueAmount: 0,
      collectedAmount: 0,
      pendingVerificationCount: 0,
      pendingVerificationAmount: 0,
    );

FinanceFlat _flat(String flatId) => FinanceFlat(
  id: flatId,
  societyId: 'society-1',
  wing: flatId == 'flat-a' ? 'A' : 'B',
  flatNumber: flatId,
);

FinancePayment _payment(String paymentId) => FinancePayment(
  id: paymentId,
  societyId: 'society-1',
  flatId: 'flat-1',
  billId: 'bill-1',
  paymentMethod: 'online',
  amount: 2500,
  status: 'completed',
  createdAt: DateTime(2026, 12, 1),
);

FinancePage<T> _page<T>() => FinancePage<T>(items: const [], total: 0);

FinanceBill _maintenanceBill(
  String id,
  int billingMonth,
  int billingYear,
  String status,
) => FinanceBill(
  id: id,
  societyId: 'society-1',
  flatId: 'flat-1',
  transactionCategory: 'residential',
  billNumber: 'BILL-$id',
  billingMonth: billingMonth,
  billingYear: billingYear,
  charges: const {'maintenance': 2500},
  totalAmount: 2500,
  dueDate: DateTime(billingYear, billingMonth + 1, 10),
  status: status,
);

FinancePayment _maintenancePayment(String id, String billId, String status) =>
    FinancePayment(
      id: id,
      societyId: 'society-1',
      flatId: 'flat-1',
      billId: billId,
      paymentMethod: 'offline',
      amount: 2500,
      status: status,
      createdAt: DateTime(2027, 2, 1),
    );
