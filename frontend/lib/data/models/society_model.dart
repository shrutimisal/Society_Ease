class SocietyModel {
  final String name;
  final String registrationNumber;
  final String address;
  final String bankName;
  final String bankAccountNumber;
  final String ifscCode;
  final String upiId;
  final String treasurerName;
  final String secretaryName;
  final int totalFlats;

  const SocietyModel({
    required this.name,
    required this.registrationNumber,
    required this.address,
    required this.bankName,
    required this.bankAccountNumber,
    required this.ifscCode,
    required this.upiId,
    required this.treasurerName,
    required this.secretaryName,
    required this.totalFlats,
  });
}
