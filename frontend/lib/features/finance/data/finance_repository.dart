import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import 'finance_models.dart';

class FinanceRepository {
  const FinanceRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  Future<FinanceDashboard> getDashboard(
    String societyId, {
    required String role,
  }) async {
    final response = await _apiClient.get(
      ApiEndpoints.dashboard(societyId),
      queryParameters: {'role': role},
    );
    return FinanceDashboard.fromJson(_object(_data(response)['dashboard']));
  }

  Future<List<FinanceFlat>> listFlats(
    String societyId, {
    required String role,
  }) async {
    final response = await _apiClient.get(
      ApiEndpoints.flats(societyId),
      queryParameters: {'role': role},
    );
    return _list(_data(response)['flats'], FinanceFlat.fromJson);
  }

  Future<FinanceFlat> getFlat(
    String societyId,
    String flatId, {
    required String role,
  }) async {
    final response = await _apiClient.get(
      ApiEndpoints.flat(societyId, flatId),
      queryParameters: {'role': role},
    );
    return FinanceFlat.fromJson(_object(_data(response)['flat']));
  }

  Future<FinanceFlat> updateFlatChargeOverrides(
    String societyId,
    String flatId, {
    required String role,
    double? maintenanceRateOverride,
    double? parkingChargeOverride,
    bool clearMaintenanceOverride = false,
    bool clearParkingOverride = false,
  }) async {
    final response = await _apiClient.patch(
      ApiEndpoints.flatChargeOverrides(societyId, flatId),
      body: {
        if (maintenanceRateOverride != null || clearMaintenanceOverride)
          'maintenanceRateOverride': clearMaintenanceOverride
              ? null
              : maintenanceRateOverride,
        if (parkingChargeOverride != null || clearParkingOverride)
          'parkingChargeOverride': clearParkingOverride
              ? null
              : parkingChargeOverride,
      },
      queryParameters: {'role': role},
    );
    return FinanceFlat.fromJson(_object(_data(response)['flat']));
  }

  Future<MaintenanceConfig> getMaintenanceConfig(
    String societyId, {
    required String role,
  }) async {
    final response = await _apiClient.get(
      ApiEndpoints.maintenanceConfig(societyId),
      queryParameters: {'role': role},
    );
    return MaintenanceConfig.fromJson(
      _object(_data(response)['maintenanceConfig']),
    );
  }

  Future<MaintenanceConfig> updateMaintenanceConfig(
    String societyId,
    Map<String, Object> updates, {
    required String role,
  }) async {
    final response = await _apiClient.patch(
      ApiEndpoints.maintenanceConfig(societyId),
      body: updates,
      queryParameters: {'role': role},
    );
    return MaintenanceConfig.fromJson(
      _object(_data(response)['maintenanceConfig']),
    );
  }

  Future<List<FinanceBill>> generateBills(
    String societyId, {
    required String role,
    required int billingMonth,
    required int billingYear,
  }) async {
    final response = await _apiClient.post(
      '${ApiEndpoints.bills(societyId)}/generate',
      body: {'billingMonth': billingMonth, 'billingYear': billingYear},
      queryParameters: {'role': role},
    );
    return _list(_data(response)['bills'], FinanceBill.fromJson);
  }

  Future<FinancePage<FinanceBill>> listBills(
    String societyId, {
    required String role,
    String? flatId,
    String? status,
    int page = 1,
    int limit = 100,
  }) async {
    final response = await _apiClient.get(
      ApiEndpoints.bills(societyId),
      queryParameters: {
        'flatId': ?flatId,
        'status': ?status,
        'page': '$page',
        'limit': '$limit',
        'role': role,
      },
    );
    final data = _data(response);
    return FinancePage(
      items: _list(data['bills'], FinanceBill.fromJson),
      total: _paginationTotal(data['pagination']),
    );
  }

  Future<FinanceBill> getBill(
    String societyId,
    String billId, {
    required String role,
  }) async {
    final response = await _apiClient.get(
      ApiEndpoints.bill(societyId, billId),
      queryParameters: {'role': role},
    );
    return FinanceBill.fromJson(_object(_data(response)['bill']));
  }

  Future<FinancePage<FinancePayment>> listPayments(
    String societyId, {
    required String role,
    String? flatId,
    String? billId,
    String? status,
    int page = 1,
    int limit = 100,
  }) async {
    final response = await _apiClient.get(
      ApiEndpoints.payments(societyId),
      queryParameters: {
        'flatId': ?flatId,
        'billId': ?billId,
        'status': ?status,
        'page': '$page',
        'limit': '$limit',
        'role': role,
      },
    );
    final data = _data(response);
    return FinancePage(
      items: _list(data['payments'], FinancePayment.fromJson),
      total: _paginationTotal(data['pagination']),
    );
  }

  Future<FinancePayment> submitOfflinePayment(
    String societyId,
    String billId, {
    required String role,
    required String offlineMode,
    String? transactionReference,
  }) async {
    final response = await _apiClient.post(
      ApiEndpoints.offlinePayment(societyId, billId),
      body: {
        'offlineMode': offlineMode,
        if (transactionReference != null &&
            transactionReference.trim().isNotEmpty)
          'transactionReference': transactionReference.trim(),
      },
      queryParameters: {'role': role},
    );
    return FinancePayment.fromJson(_object(_data(response)['payment']));
  }

  Future<RazorpayOrder> createRazorpayOrder(
    String societyId,
    String billId, {
    required String role,
  }) async {
    final response = await _apiClient.post(
      ApiEndpoints.razorpayOrder(societyId, billId),
      queryParameters: {'role': role},
    );
    return RazorpayOrder.fromJson(_object(_data(response)['order']));
  }

  Future<({FinancePayment payment, List<FinanceReceipt> receipts})>
  verifyRazorpayPayment(
    String societyId, {
    required String role,
    required String orderId,
    required String paymentId,
    required String signature,
  }) async {
    final response = await _apiClient.post(
      ApiEndpoints.razorpayVerify(societyId),
      body: {
        'razorpay_order_id': orderId,
        'razorpay_payment_id': paymentId,
        'razorpay_signature': signature,
      },
      queryParameters: {'role': role},
    );
    final data = _data(response);
    return (
      payment: FinancePayment.fromJson(_object(data['payment'])),
      receipts: _list(data['receipts'], FinanceReceipt.fromJson),
    );
  }

  Future<({FinancePayment payment, List<FinanceReceipt> receipts})>
  verifyPayment(
    String societyId,
    String paymentId, {
    required String role,
    required bool approve,
    String? rejectionReason,
  }) async {
    final response = await _apiClient.patch(
      ApiEndpoints.verifyPayment(societyId, paymentId),
      body: {
        'decision': approve ? 'approve' : 'reject',
        if (!approve) 'rejectionReason': rejectionReason?.trim(),
      },
      queryParameters: {'role': role},
    );
    final data = _data(response);
    return (
      payment: FinancePayment.fromJson(_object(data['payment'])),
      receipts: _list(data['receipts'], FinanceReceipt.fromJson),
    );
  }

  Future<FinancePage<FinanceReceipt>> listReceipts(
    String societyId, {
    required String role,
    String? flatId,
    String? chargeType,
    int page = 1,
    int limit = 100,
  }) async {
    final response = await _apiClient.get(
      ApiEndpoints.receipts(societyId),
      queryParameters: {
        'flatId': ?flatId,
        'chargeType': ?chargeType,
        'page': '$page',
        'limit': '$limit',
        'role': role,
      },
    );
    final data = _data(response);
    return FinancePage(
      items: _list(data['receipts'], FinanceReceipt.fromJson),
      total: _paginationTotal(data['pagination']),
    );
  }

  Future<FinanceReceipt> getReceipt(
    String societyId,
    String receiptId, {
    required String role,
  }) async {
    final response = await _apiClient.get(
      ApiEndpoints.receipt(societyId, receiptId),
      queryParameters: {'role': role},
    );
    return FinanceReceipt.fromJson(_object(_data(response)['receipt']));
  }

  Map<String, dynamic> _data(Map<String, dynamic> response) =>
      _object(response['data']);

  Map<String, dynamic> _object(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const FormatException('The server returned an invalid response.');
  }

  List<T> _list<T>(Object? value, T Function(Map<String, dynamic>) parse) {
    if (value is! List) {
      throw const FormatException('The server returned an invalid list.');
    }
    return value.map((item) => parse(_object(item))).toList(growable: false);
  }

  int _paginationTotal(Object? value) {
    final pagination = _object(value);
    final total = pagination['total'];
    if (total is num && total >= 0) return total.toInt();
    throw const FormatException('The server returned invalid pagination.');
  }
}
