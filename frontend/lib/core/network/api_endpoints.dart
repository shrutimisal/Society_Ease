abstract final class ApiEndpoints {
  static const login = '/auth/login';
  static const register = '/auth/register';
  static const logout = '/auth/logout';
  static const currentUser = '/auth/me';
  static const societies = '/societies';

  static String membership(String societyId) =>
      '/societies/$societyId/membership';

  static String society(String societyId) => '/societies/$societyId';
  static String flats(String societyId) => '${society(societyId)}/flats';
  static String flat(String societyId, String flatId) =>
      '${flats(societyId)}/$flatId';
  static String shops(String societyId) => '${society(societyId)}/shops';
  static String shop(String societyId, String shopId) =>
      '${shops(societyId)}/$shopId';
  static String maintenanceConfig(String societyId) =>
      '${society(societyId)}/maintenance-config';
  static String shopMaintenanceConfig(String societyId) =>
      '${society(societyId)}/shop-maintenance-config';
  static String dashboard(String societyId) =>
      '${society(societyId)}/dashboard';
  static String bills(String societyId) => '${society(societyId)}/bills';
  static String shopBillsGenerate(String societyId) =>
      '${society(societyId)}/shop-bills/generate';
  static String bill(String societyId, String billId) =>
      '${bills(societyId)}/$billId';
  static String offlinePayment(String societyId, String billId) =>
      '${bill(societyId, billId)}/payments/offline';
  static String razorpayOrder(String societyId, String billId) =>
      '${bill(societyId, billId)}/payments/razorpay/order';
  static String payments(String societyId) => '${society(societyId)}/payments';
  static String razorpayVerify(String societyId) =>
      '${payments(societyId)}/razorpay/verify';
  static String verifyPayment(String societyId, String paymentId) =>
      '${payments(societyId)}/$paymentId/verification';
  static String receipts(String societyId) => '${society(societyId)}/receipts';
  static String receipt(String societyId, String receiptId) =>
      '${receipts(societyId)}/$receiptId';
}
