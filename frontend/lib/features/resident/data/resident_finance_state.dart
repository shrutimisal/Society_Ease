import 'package:flutter/widgets.dart';

import '../../../features/auth/data/auth_models.dart';
import '../../../features/finance/data/finance_models.dart';
import '../../../features/finance/data/finance_repository.dart';

class ResidentFinanceData {
  const ResidentFinanceData({
    required this.dashboard,
    this.flat,
    this.shops = const [],
    required this.bills,
    required this.payments,
    required this.receipts,
  });

  final FinanceDashboard dashboard;
  final FinanceFlat? flat;
  final List<FinanceShop> shops;
  final List<FinanceBill> bills;
  final List<FinancePayment> payments;
  final List<FinanceReceipt> receipts;
}

class ResidentMaintenanceSummary {
  const ResidentMaintenanceSummary({this.paidUpToBill, this.pendingBill});

  final FinanceBill? paidUpToBill;
  final FinanceBill? pendingBill;

  factory ResidentMaintenanceSummary.fromRecords({
    required Iterable<FinanceBill> bills,
    Iterable<FinancePayment> payments = const [],
  }) {
    final pendingPaymentBillIds = payments
        .where((payment) => payment.status == 'pending_verification')
        .map((payment) => payment.billId)
        .toSet();
    final maintenanceBills = bills.where((bill) => !bill.isShopBill).toList()
      ..sort(_compareBillingCycles);

    FinanceBill? paidUpToBill;
    FinanceBill? pendingBill;
    for (final bill in maintenanceBills) {
      final fullyPaid =
          bill.status.toLowerCase() == 'paid' &&
          !pendingPaymentBillIds.contains(bill.id);
      if (!fullyPaid) {
        pendingBill = bill;
        break;
      }
      paidUpToBill = bill;
    }

    return ResidentMaintenanceSummary(
      paidUpToBill: paidUpToBill,
      pendingBill: pendingBill,
    );
  }
}

int _compareBillingCycles(FinanceBill left, FinanceBill right) {
  final yearComparison = left.billingYear.compareTo(right.billingYear);
  if (yearComparison != 0) return yearComparison;
  final monthComparison = left.billingMonth.compareTo(right.billingMonth);
  if (monthComparison != 0) return monthComparison;
  return left.dueDate.compareTo(right.dueDate);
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
  List<FinanceShop> _shops = const [];
  List<FinanceBill> _bills = const [];
  List<FinancePayment> _payments = const [];
  List<FinanceReceipt> _receipts = const [];

  Object? dashboardError;
  Object? flatError;
  Object? shopsError;
  Object? billsError;
  Object? paymentsError;
  Object? receiptsError;

  bool isLoading = false;
  bool isRefreshing = false;
  bool dashboardLoading = false;
  bool flatLoading = false;
  bool shopsLoading = false;
  bool billsLoading = false;
  bool paymentsLoading = false;
  bool receiptsLoading = false;
  bool _disposed = false;
  int _refreshGeneration = 0;

  String get _activeRole => _membership.role;
  bool get isShopOwnerOnly => _activeRole == 'shop_owner';
  bool get hasFlat => _activeRole == 'resident' && _membership.hasFlat;
  bool get hasShops => _membership.hasShops;

  String? get _listFlatIdFilter =>
      _activeRole == 'resident' && !_membership.hasShops
      ? _membership.flatId
      : null;

  ResidentFinanceData? get data {
    final dashboard = _dashboard;
    if (dashboard == null) return null;
    return ResidentFinanceData(
      dashboard: dashboard,
      flat: _flat,
      shops: _shops,
      bills: _bills,
      payments: _payments,
      receipts: _receipts,
    );
  }

  Object? get error => dashboardError;

  FinanceDashboard? get dashboard => _dashboard;
  FinanceFlat? get flat => _flat;
  List<FinanceShop> get shops => _shops;
  List<FinanceBill> get bills => _bills;
  List<FinanceBill> get flatBills =>
      _bills.where((bill) => !bill.isShopBill).toList(growable: false);
  List<FinanceBill> get shopBills =>
      _bills.where((bill) => bill.isShopBill).toList(growable: false);
  List<FinancePayment> get payments => _payments;
  List<FinanceReceipt> get receipts => _receipts;

  List<FinanceBill> billsForShop(String shopId) =>
      _bills.where((bill) => bill.shopId == shopId).toList(growable: false);

  bool _hasValidScope() =>
      (_activeRole == 'resident' &&
          _membership.flatId != null &&
          _membership.flatId!.isNotEmpty) ||
      (_activeRole == 'shop_owner' && _membership.hasShops);

  Future<void> refresh() async {
    if (_activeRole != 'resident' && _activeRole != 'shop_owner') {
      _setInvalidScope(
        StateError('A resident or shop owner membership is required.'),
      );
      return;
    }
    if (_activeRole == 'resident' &&
        (_membership.flatId == null || _membership.flatId!.isEmpty)) {
      _setInvalidScope(
        StateError('Your resident flat is not linked to this membership.'),
      );
      return;
    }
    if (_activeRole == 'shop_owner' && !_membership.hasShops) {
      _setInvalidScope(
        StateError('No shops are linked to this shop owner membership.'),
      );
      return;
    }

    final generation = ++_refreshGeneration;
    isLoading = true;
    isRefreshing = true;
    dashboardLoading = true;
    flatLoading = hasFlat;
    shopsLoading = hasShops;
    billsLoading = true;
    paymentsLoading = true;
    receiptsLoading = true;
    dashboardError = null;
    flatError = null;
    shopsError = null;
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
      if (hasFlat) _loadFlat(generation),
      if (hasShops) _loadShops(generation),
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

  Future<void> retryShops() {
    shopsError = null;
    shopsLoading = true;
    return _retrySection(_loadShops);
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
    if (!_hasValidScope() || _dashboard == null) {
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
        role: _activeRole,
      );
      if (!_isCurrent(generation)) return false;
      if (dashboard.role != _activeRole) {
        throw const FormatException(
          'The server returned data for a different dashboard scope.',
        );
      }
      if (_activeRole == 'resident' &&
          dashboard.flatId != null &&
          dashboard.flatId != _membership.flatId) {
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
        role: _activeRole,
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

  Future<void> _loadShops(int generation) async {
    try {
      final shops = await _repository.listShops(
        _membership.societyId,
        role: _activeRole,
      );
      if (!_isCurrent(generation)) return;
      if (shops.any((shop) => shop.societyId != _membership.societyId)) {
        throw const FormatException(
          'The server returned shop information outside this membership scope.',
        );
      }
      _shops = shops;
      shopsError = null;
    } catch (exception) {
      if (_isCurrent(generation)) shopsError = exception;
    } finally {
      if (_isCurrent(generation)) shopsLoading = false;
    }
  }

  Future<void> _loadBills(int generation) async {
    try {
      final bills = await _loadPages(
        (page) => _repository.listBills(
          _membership.societyId,
          role: _activeRole,
          flatId: _listFlatIdFilter,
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
          role: _activeRole,
          flatId: _listFlatIdFilter,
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
          role: _activeRole,
          flatId: _listFlatIdFilter,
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
    shopsLoading = false;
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
      _repository.getBill(_membership.societyId, billId, role: _activeRole);

  Future<FinanceReceipt> getReceipt(String receiptId) => _repository.getReceipt(
    _membership.societyId,
    receiptId,
    role: _activeRole,
  );

  Future<List<FinancePayment>> listBillPayments(String billId) async =>
      (await _repository.listPayments(
        _membership.societyId,
        role: _activeRole,
        flatId: _listFlatIdFilter,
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
    role: _activeRole,
  );

  Future<FinancePayment> submitOfflinePayment({
    required String billId,
    required String offlineMode,
    String? transactionReference,
  }) => _repository.submitOfflinePayment(
    _membership.societyId,
    billId,
    role: _activeRole,
    offlineMode: offlineMode,
    transactionReference: transactionReference,
  );

  Future<RazorpayOrder> createRazorpayOrder(String billId) => _repository
      .createRazorpayOrder(_membership.societyId, billId, role: _activeRole);

  Future<({FinancePayment payment, List<FinanceReceipt> receipts})>
  verifyRazorpayPayment({
    required String orderId,
    required String paymentId,
    required String signature,
  }) => _repository.verifyRazorpayPayment(
    _membership.societyId,
    role: _activeRole,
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
