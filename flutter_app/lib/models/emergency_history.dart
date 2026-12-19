class EmergencyHistory {
  const EmergencyHistory({
    required this.id,
    required this.type,
    required this.timestamp,
    required this.status,
    this.latitude,
    this.longitude,
    this.speed,
    this.satellites,
    this.contactNumber,
  });

  final String id;
  final String type;
  final DateTime timestamp;
  final String status;
  final double? latitude;
  final double? longitude;
  final double? speed;
  final int? satellites;
  final String? contactNumber;

  bool get hasValidLocation {
    return latitude != null &&
        longitude != null &&
        latitude != 0 &&
        longitude != 0;
  }

  Map<String, dynamic> toJson() {
    return {
      "id": id,
      "type": type,
      "timestamp": timestamp.toIso8601String(),
      "status": status,
      "latitude": latitude,
      "longitude": longitude,
      "speed": speed,
      "satellites": satellites,
      "contactNumber": contactNumber,
    };
  }

  factory EmergencyHistory.fromJson(
    Map<String, dynamic> json,
  ) {
    final parsedTimestamp =
        DateTime.tryParse(
          json["timestamp"] as String? ?? "",
        ) ??
        DateTime.now();

    final storedId =
        (json["id"] as String?)?.trim();

    return EmergencyHistory(
      id: storedId == null || storedId.isEmpty
          ? parsedTimestamp.microsecondsSinceEpoch.toString()
          : storedId,
      type:
          json["type"] as String? ??
          "Unknown Emergency",
      timestamp: parsedTimestamp,
      status:
          json["status"] as String? ??
          "RECEIVED",
      latitude:
          (json["latitude"] as num?)?.toDouble(),
      longitude:
          (json["longitude"] as num?)?.toDouble(),
      speed:
          (json["speed"] as num?)?.toDouble(),
      satellites:
          (json["satellites"] as num?)?.toInt(),
      contactNumber:
          json["contactNumber"] as String?,
    );
  }
}
