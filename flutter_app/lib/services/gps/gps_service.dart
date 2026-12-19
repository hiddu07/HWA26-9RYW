import 'package:flutter/foundation.dart';

class GPSService extends ChangeNotifier {
  GPSService._();

  static final GPSService instance = GPSService._();

  // =====================================================
  // GPS DATA
  // =====================================================

  String status = "SEARCHING";

  int satellites = 0;

  double latitude = 0.0;
  double longitude = 0.0;
  double speed = 0.0;
  double altitude = 0.0;

  bool get hasFix => status == "FIXED";

  // =====================================================
  // DATA BUFFER
  // =====================================================

  String _buffer = "";

  // =====================================================
  // RECEIVE BLUETOOTH DATA
  // =====================================================

  void processChunk(String chunk) {
    _buffer += chunk;

    // Split incoming data into complete lines
    while (_buffer.contains('\n')) {
      final index = _buffer.indexOf('\n');

      String line = _buffer.substring(0, index).trim();

      _buffer = _buffer.substring(index + 1);

      if (line.isEmpty) {
        continue;
      }

      processLine(line);
    }
  }

  // =====================================================
  // PROCESS ONE GPS LINE
  // =====================================================

  void processLine(String line) {
    debugPrint("GPS Flutter Received: $line");

    // GPS STATUS
    if (line.startsWith("GPS_STATUS:")) {
      status = line.substring("GPS_STATUS:".length).trim();

      notifyListeners();
      return;
    }

    // SATELLITES
    if (line.startsWith("SAT:")) {
      satellites =
          int.tryParse(line.substring(4).trim()) ?? 0;

      notifyListeners();
      return;
    }

    // LATITUDE
    if (line.startsWith("LAT:")) {
      latitude =
          double.tryParse(line.substring(4).trim()) ?? 0.0;

      notifyListeners();
      return;
    }

    // LONGITUDE
    if (line.startsWith("LON:")) {
      longitude =
          double.tryParse(line.substring(4).trim()) ?? 0.0;

      notifyListeners();
      return;
    }

    // SPEED
    if (line.startsWith("SPEED:")) {
      speed =
          double.tryParse(line.substring(6).trim()) ?? 0.0;

      notifyListeners();
      return;
    }

    // ALTITUDE
    if (line.startsWith("ALT:")) {
      altitude =
          double.tryParse(line.substring(4).trim()) ?? 0.0;

      notifyListeners();
      return;
    }

    // END OF GPS PACKET
    if (line == "END_GPS") {
      debugPrint(
        "GPS PACKET COMPLETE: "
        "$latitude, $longitude, $speed km/h",
      );

      notifyListeners();
    }
  }

  // =====================================================
  // RESET GPS DATA
  // =====================================================

  void reset() {
    status = "SEARCHING";
    satellites = 0;
    latitude = 0.0;
    longitude = 0.0;
    speed = 0.0;
    altitude = 0.0;

    _buffer = "";

    notifyListeners();
  }
}