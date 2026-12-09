class LocationItem {
  const LocationItem({
    required this.id,
    required this.latitude,
    required this.longitude,
    this.clientCode,
    this.userId,
    this.branchId,
    this.address,
    this.createdOn,
    this.lastUpdated,
    this.statusType,
  });

  final int id;
  final String? clientCode;
  final int? userId;
  final int? branchId;
  final String latitude;
  final String longitude;
  final String? address;
  final String? createdOn;
  final String? lastUpdated;
  final bool? statusType;

  static bool? _status(dynamic value) {
    if (value == null) return null;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = value.toString().trim().toLowerCase();
    if (text == 'true' || text == '1') return true;
    if (text == 'false' || text == '0') return false;
    return null;
  }

  factory LocationItem.fromJson(Map<String, dynamic> json) {
    num? asNum(dynamic value) => value is num ? value : num.tryParse(value?.toString() ?? '');
    return LocationItem(
      id: asNum(json['Id'] ?? json['id'])?.toInt() ?? 0,
      clientCode: (json['ClientCode'] ?? json['clientCode'])?.toString(),
      userId: asNum(json['UserId'] ?? json['userId'])?.toInt(),
      branchId: asNum(json['BranchId'] ?? json['branchId'])?.toInt(),
      latitude: (json['Latitude'] ?? json['latitude'])?.toString() ?? '0',
      longitude: (json['Longitude'] ?? json['longitude'])?.toString() ?? '0',
      address: (json['Address'] ?? json['address'])?.toString(),
      createdOn: (json['CreatedOn'] ?? json['createdOn'])?.toString(),
      lastUpdated: (json['LastUpdated'] ?? json['lastUpdated'])?.toString(),
      statusType: _status(json['StatusType'] ?? json['statusType']),
    );
  }

  Map<String, Object?> toMap() => {
        'Id': id,
        'ClientCode': clientCode,
        'UserId': userId,
        'BranchId': branchId,
        'Latitude': latitude,
        'Longitude': longitude,
        'Address': address,
        'CreatedOn': createdOn,
        'LastUpdated': lastUpdated,
        'StatusType': statusType == true ? 1 : 0,
      };

  factory LocationItem.fromMap(Map<String, Object?> map) {
    return LocationItem(
      id: (map['Id'] as num?)?.toInt() ?? 0,
      clientCode: map['ClientCode']?.toString(),
      userId: (map['UserId'] as num?)?.toInt(),
      branchId: (map['BranchId'] as num?)?.toInt(),
      latitude: map['Latitude']?.toString() ?? '0',
      longitude: map['Longitude']?.toString() ?? '0',
      address: map['Address']?.toString(),
      createdOn: map['CreatedOn']?.toString(),
      lastUpdated: map['LastUpdated']?.toString(),
      statusType: map['StatusType'] == 1,
    );
  }
}
