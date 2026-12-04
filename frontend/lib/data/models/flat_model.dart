class FlatModel {
  final String id;
  final String flatNumber;
  final String wing;
  final int floor;
  final String type; // '1BHK' or '2BHK'
  final int carpetAreaSqFt;
  final String residentName;
  final String contactPhone;
  final String contactEmail;
  final String occupancyStatus; // 'Owner Occupied', 'Tenant'
  final String parkingSlot;
  double? maintenanceOverride;
  double? parkingMaintenanceOverride;
  double currentDue;
  String paymentStatus; // 'paid', 'unpaid', 'overdue', 'pending_verification'

  FlatModel({
    required this.id,
    required this.flatNumber,
    required this.wing,
    required this.floor,
    required this.type,
    required this.carpetAreaSqFt,
    required this.residentName,
    required this.contactPhone,
    required this.contactEmail,
    required this.occupancyStatus,
    required this.parkingSlot,
    this.maintenanceOverride,
    this.parkingMaintenanceOverride,
    required this.currentDue,
    required this.paymentStatus,
  });

  bool get hasParking => parkingSlot.isNotEmpty;

  FlatModel copyWith({
    String? id,
    String? flatNumber,
    String? wing,
    int? floor,
    String? type,
    int? carpetAreaSqFt,
    String? residentName,
    String? contactPhone,
    String? contactEmail,
    String? occupancyStatus,
    String? parkingSlot,
    double? maintenanceOverride,
    double? parkingMaintenanceOverride,
    double? currentDue,
    String? paymentStatus,
  }) {
    return FlatModel(
      id: id ?? this.id,
      flatNumber: flatNumber ?? this.flatNumber,
      wing: wing ?? this.wing,
      floor: floor ?? this.floor,
      type: type ?? this.type,
      carpetAreaSqFt: carpetAreaSqFt ?? this.carpetAreaSqFt,
      residentName: residentName ?? this.residentName,
      contactPhone: contactPhone ?? this.contactPhone,
      contactEmail: contactEmail ?? this.contactEmail,
      occupancyStatus: occupancyStatus ?? this.occupancyStatus,
      parkingSlot: parkingSlot ?? this.parkingSlot,
      maintenanceOverride: maintenanceOverride ?? this.maintenanceOverride,
      parkingMaintenanceOverride:
          parkingMaintenanceOverride ?? this.parkingMaintenanceOverride,
      currentDue: currentDue ?? this.currentDue,
      paymentStatus: paymentStatus ?? this.paymentStatus,
    );
  }
}
