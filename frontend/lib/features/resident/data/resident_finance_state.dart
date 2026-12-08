import 'package:flutter/widgets.dart';

import '../../../features/auth/data/auth_models.dart';
import '../../../features/finance/data/finance_models.dart';
import '../../../features/finance/data/finance_repository.dart';

class ResidentFinanceData {
  const ResidentFinanceData({
    required this.dashboard,
    this.flat,
    required this.bills,
    required this.payments,
    required this.receipts,
  });

  final FinanceDashboard dashboard;
  final FinanceFlat? flat;
  final List<FinanceBill> bills;
  final List<FinancePayment> payments;
  final List<FinanceReceipt> receipts;
}

class ResidentFinanceController extends ChangeNotifier {
  ResidentFinanceController({
    required FinanceRepository repository,
    required SocietyMembership membership,
  }) : _repository = repository,
       _membership = membership;

  final FinanceRepository _repository;
  final SocietyMembership _membership;

  FinanceDashboard? _dashboard;
  FinanceFlat? _flat;
  List<FinanceBill> _bills = const [];
  List<FinancePayment> _payments = const [];
  List<FinanceReceipt> _receipts = const [];

  Object? dashboardError;
  Object? flatError;
  Object? billsError;
  Object? paymentsError;
  Object? receiptsError;

  bool isLoading = false;
  bool isRefreshing = false;
  bool dashboardLoading = false;
  bool flatLoading = false;
  bool billsLoading = false;
  bool paymentsLoading = false;
  bool receiptsLoading = false;
  bool _disposed = false;
  int _refreshGeneration = 0;

  ResidentFinanceData? get data {
    final dashboard = _dashboard;
    if (dashboard == null) return null;
    return ResidentFinanceData(
      dashboard: dashboard,
      flat: _flat,
      bills: _bills,
      payments: _payments,
      receipts: _receipts,
    );
  }

  Object? get error => dashboardError;

  FinanceDashboard? get dashboard => _dashboard;
  FinanceFlat? get flat => _flat;
  List<FinanceBill> get bills => _bills;
  List<FinancePayment> get payments => _payments;
  List<FinanceReceipt> get receipts => _receipts;

  Future<void> refresh() async {
    if (_membership.role != 'resident') {
      _setInvalidScope(StateError('A resident membership is required.'));
      return;
    }
    if (_membership.flatId == null || _membership.flatId!.isEmpty) {
      _setInvalidScope(
        StateError('Your resident flat is not linked to this membership.'),
      );
      return;
    }

    final generation = ++_refreshGeneration;
    isLoading = true;
    isRefreshing = true;
    dashboardLoading = true;
    flatLoading = true;
    billsLoading = true;
    paymentsLoading = true;
    receiptsLoading = true;
    dashboardError = null;
    flatError = null;
    billsError = null;
    paymentsError = null;
    receiptsError = null;
    _notifyListeners();

    final summaryLoaded = await _loadDashboard(generation);
    if (!_isCurrent(generation) || !summaryLoaded) {
      if (_isCurrent(generation)) {
        isLoading = false;
        isRefreshing = false;
        _notifyListeners();
      }
      return;
    }

    isLoading = false;
    _notifyListeners();

    await Future.wait([
      _loadFlat(generation),
      _loadBills(generation),
      _loadPayments(generation),
      _loadReceipts(generation),
    ]);
    if (_isCurrent(generation)) {
      isRefreshing = false;
      _notifyListeners();
    }
  }

  Future<void> retryDashboard() => refresh();

  Future<void> retryFlat() {
    flatError = null;
    flatLoading = true;
    return _retrySection(_loadFlat);
  }

  Future<void> retryBills() {
    billsError = null;
    billsLoading = true;
    return _retrySection(_loadBills);
  }

  Future<void> retryPayments() {
    paymentsError = null;
    paymentsLoading = true;
    return _retrySection(_loadPayments);
  }

  Future<void> retryReceipts() {
    receiptsError = null;
    receiptsLoading = true;
    return _retrySection(_loadReceipts);
  }

  Future<void> _retrySection(
    Future<void> Function(int generation) loader,
  ) async {
    if (_membership.role != 'resident' ||
        _membership.flatId == null ||
        _membership.flatId!.isEmpty ||
        _dashboard == null) {
      return refresh();
    }
    final generation = ++_refreshGeneration;
    isRefreshing = true;
    _notifyListeners();
    await loader(generation);
    if (_isCurrent(generation)) {
      isRefreshing = false;
      _notifyListeners();
    }
  }

  Future<bool> _loadDashboard(int generation) async {
    try {
      final dashboard = await _repository.getDashboard(
        _membership.societyId,
        role: 'resident',
      );
      if (!_isCurrent(generation)) return false;
      if (dashboard.role != 'resident' ||
          (dashboard.flatId != null &&
              dashboard.flatId != _membership.flatId)) {
        throw const FormatException(
          'The server returned data for a different dashboard scope.',
        );
      }
      _dashboard = dashboard;
      dashboardError = null;
      return true;
    } catch (exception) {
      if (_isCurrent(generation)) dashboardError = exception;
      return false;
    } finally {
      if (_isCurrent(generation)) dashboardLoading = false;
    }
  }

  Future<void> _loadFlat(int generation) async {
    try {
      final flat = await _repository.getFlat(
        _membership.societyId,
        _membership.flatId!,
        role: 'resident',
      );
      if (!_isCurrent(generation)) return;
      if (flat.id != _membership.flatId ||
          flat.societyId != _membership.societyId) {
        throw const FormatException(
          'The server returned flat information outside this membership scope.',
        );
      }
      _flat = flat;
      flatError = null;
    } catch (exception) {
      if (_isCurrent(generation)) flatError = exception;
    } finally {
      if (_isCurrent(generation)) flatLoading = false;
    }
  }

  Future<void> _loadBills(int generation) async {
    try {
      final bills = await _loadPages(
        (page) => _repository.listBills(
          _membership.societyId,
          role: 'resident',
          flatId: _membership.flatId,
          page: page,
          limit: 100,
        ),
      );
      if (!_isCurrent(generation)) return;
      _bills = bills;
      billsError = null;
    } catch (exception) {
      if (_isCurrent(generation)) billsError = exception;
    } finally {
      if (_isCurrent(generation)) billsLoading = false;
    }
  }

  Future<void> _loadPayments(int generation) async {
    try {
      final payments = await _loadPages(
        (page) => _repository.listPayments(
          _membership.societyId,
          role: 'resident',
          flatId: _membership.flatId,
          page: page,
          limit: 100,
        ),
      );
      if (!_isCurrent(generation)) return;
      _payments = payments;
      paymentsError = null;
    } catch (exception) {
      if (_isCurrent(generation)) paymentsError = exception;
    } finally {
      if (_isCurrent(generation)) paymentsLoading = false;
    }
  }

  Future<void> _loadReceipts(int generation) async {
    try {
      final receipts = await _loadPages(
        (page) => _repository.listReceipts(
          _membership.societyId,
          role: 'resident',
          flatId: _membership.flatId,
          page: page,
          limit: 100,
        ),
      );
      if (!_isCurrent(generation)) return;
      _receipts = receipts;
      receiptsError = null;
    } catch (exception) {
      if (_isCurrent(generation)) receiptsError = exception;
    } finally {
      if (_isCurrent(generation)) receiptsLoading = false;
    }
  }

  bool _isCurrent(int generation) =>
      !_disposed && generation == _refreshGeneration;

  void _setInvalidScope(Object exception) {
    dashboardError = exception;
    isLoading = false;
    isRefreshing = false;
    dashboardLoading = false;
    flatLoading = false;
    billsLoading = false;
    paymentsLoading = false;
    receiptsLoading = false;
    _notifyListeners();
  }

  void _notifyListeners() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _refreshGeneration++;
    super.dispose();
  }

  Future<FinanceBill> getBill(String billId) =>
      _repository.getBill(_membership.societyId, billId, role: 'resident');

  Future<FinanceReceipt> getReceipt(String receiptId) => _repository.getReceipt(
    _membership.societyId,
    receiptId,
    role: 'resident',
  );

  Future<List<FinancePayment>> listBillPayments(String billId) async =>
      (await _repository.listPayments(
        _membership.societyId,
        role: 'resident',
        flatId: _membership.flatId,
        billId: billId,
        limit: 100,
      )).items;

  Future<List<T>> _loadPages<T>(
    Future<FinancePage<T>> Function(int page) loadPage,
  ) async {
    final first = await loadPage(1);
    final items = [...first.items];
    var page = 2;
    while (items.length < first.total) {
      final next = await loadPage(page++);
      if (next.items.isEmpty) break;
      items.addAll(next.items);
    }
    return items;
  }

  Future<FinanceFlat> getResidentFlat() => _repository.getFlat(
    _membership.societyId,
    _membership.flatId!,
    role: 'resident',
  );

  Future<FinancePayment> submitOfflinePayment({
    required String billId,
    required String offlineMode,
    String? transactionReference,
  }) => _repository.submitOfflinePayment(
    _membership.societyId,
    billId,
    role: 'resident',
    offlineMode: offlineMode,
    transactionReference: transactionReference,
  );

  Future<RazorpayOrder> createRazorpayOrder(String billId) => _repository
      .createRazorpayOrder(_membership.societyId, billId, role: 'resident');

  Future<({FinancePayment payment, List<FinanceReceipt> receipts})>
  verifyRazorpayPayment({
    required String orderId,
    required String paymentId,
    required String signature,
  }) => _repository.verifyRazorpayPayment(
    _membership.societyId,
    role: 'resident',
    orderId: orderId,
    paymentId: paymentId,
    signature: signature,
  );
}

class ResidentFinanceProvider
    extends InheritedNotifier<ResidentFinanceController> {
  const ResidentFinanceProvider({
    super.key,
    required ResidentFinanceController controller,
    required super.child,
  }) : super(notifier: controller);

  static ResidentFinanceController of(BuildContext context) {
    final provider = context
        .dependOnInheritedWidgetOfExactType<ResidentFinanceProvider>();
    assert(provider != null, 'No ResidentFinanceProvider found in context');
    return provider!.notifier!;
  }
}
