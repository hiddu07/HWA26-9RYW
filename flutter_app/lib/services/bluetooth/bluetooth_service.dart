import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../gps/gps_service.dart';
import '../history_service.dart';

class SecureBluetoothService {
  SecureBluetoothService._() {
    // FlutterBluePlus recommends per-device operation queues for multi-device
    // applications so work for different phones does not unnecessarily block
    // one another.
    FlutterBluePlus.setOperationQueueMode(
      OperationQueueMode.perDevice,
    );
  }

  static final SecureBluetoothService instance =
      SecureBluetoothService._();

  // ============================================================
  // SECURE360 BLE CONFIGURATION
  // ============================================================

  static const String deviceName = "SECURE360_BLE";

  // Service used by the working ESP32 BLE test.
  static const String serviceUuid =
      "4fafc201-1fb5-459e-8fcc-c5c9c331914b";

  // ESP32 -> Flutter
  // Notifications / emergency / GPS data.
  static const String txCharacteristicUuid =
      "beb5483e-36e1-4688-b7f5-ea07361b26a8";

  // Flutter -> ESP32
  //
  // Flutter -> ESP32 command characteristic implemented by the
  // current Secure360 multi-device firmware.
  static const String rxCharacteristicUuid =
      "beb5483e-36e1-4688-b7f5-ea07361b26a9";

  // ============================================================
  // CONNECTION
  // ============================================================

  BluetoothDevice? connectedDevice;

  BluetoothCharacteristic? _txCharacteristic;
  BluetoothCharacteristic? _rxCharacteristic;

  String? connectedAddress;

  // ============================================================
  // CONNECTION STATUS
  // ============================================================

  /*
    Possible values:

    DISCONNECTED
    CONNECTING
    CONNECTED
    RECONNECTING
  */

  final ValueNotifier<String> connectionStatus =
      ValueNotifier<String>("DISCONNECTED");

  // ============================================================
  // AUTO RECONNECT
  // ============================================================

  bool _autoReconnectEnabled = false;

  bool _reconnectInProgress = false;

  Timer? _reconnectTimer;

  // Fast but bounded reconnect interval.
  // Only one reconnect attempt can run at a time.
  static const Duration reconnectDelay =
      Duration(seconds: 1);

  static const Duration connectTimeout =
      Duration(seconds: 15);

  // ============================================================
  // BLE SUBSCRIPTIONS
  // ============================================================

  StreamSubscription<List<int>>? _notificationSubscription;

  StreamSubscription<BluetoothConnectionState>?
      _connectionStateSubscription;

  // ============================================================
  // GPS
  // ============================================================

  final GPSService gpsService =
      GPSService.instance;

  final EmergencyHistoryService historyService =
      EmergencyHistoryService.instance;

  String? _lastHistoryEventType;
  DateTime? _lastHistoryEventTime;
  String? _lastHistoryEntryId;

  // ============================================================
  // SECURE360 EMERGENCY STATUS
  // ============================================================

  /*
    ESP32 -> Flutter:

    SECURE360_EVENT|NORMAL

    SECURE360_EVENT|ACCIDENT_EMERGENCY

    SECURE360_EVENT|WOMEN_SAFETY_EMERGENCY

    SECURE360_EVENT|ACCIDENT_CANCELLED

    SECURE360_EVENT|ACCIDENT_NOT_BADLY_INJURED

    SECURE360_EVENT|ACCIDENT_NO_RESPONSE
  */

  final ValueNotifier<String> emergencyStatus =
      ValueNotifier<String>("NORMAL");

  // True only on the phone that pressed SEND SOS.
  // The ESP32 still broadcasts the same emergency to all connected phones.
  final ValueNotifier<bool> localWomenSafetyTriggered =
      ValueNotifier<bool>(false);

  // ============================================================
  // LAST RECEIVED LINE
  // ============================================================

  final ValueNotifier<String> lastReceivedLine =
      ValueNotifier<String>("");

  // ============================================================
  // EMERGENCY CONTACT
  // ============================================================

  String emergencyContactNumber =
      "6305747281";

  void setEmergencyContactNumber(
    String number,
  ) {
    final cleaned =
        number.trim();

    emergencyContactNumber =
        cleaned.isEmpty
            ? "Not configured"
            : cleaned;
  }

  // A GPS location is usable for history/Google Maps whenever the
  // latitude and longitude are non-zero. This intentionally does not
  // require GPSService.hasFix because the ESP32 presentation Plan-B
  // location is sent with GPS_STATUS:CONNECTED and valid coordinates.
  bool _hasUsableGPSLocation() {
    return gpsService.latitude != 0.0 &&
        gpsService.longitude != 0.0;
  }

  // ============================================================
  // SHOW EMERGENCY DETAILS
  // ============================================================

  bool get showEmergencyDetails =>
      emergencyStatus.value ==
              "ACCIDENT_EMERGENCY" ||
      emergencyStatus.value ==
              "WOMEN_SAFETY_EMERGENCY" ||
      emergencyStatus.value ==
              "ACCIDENT_NO_RESPONSE";

  // ============================================================
  // SCANNING
  // ============================================================
  Future<bool> _ensureBluetoothReady() async {
    try {
      if (!await FlutterBluePlus.isSupported) {
        debugPrint("Bluetooth LE is not supported on this device.");
        return false;
      }

      final state = FlutterBluePlus.adapterStateNow;
      if (state == BluetoothAdapterState.on) {
        return true;
      }

      await FlutterBluePlus.adapterState
          .where((value) => value == BluetoothAdapterState.on)
          .first
          .timeout(const Duration(seconds: 10));

      return true;
    } catch (e) {
      debugPrint("Bluetooth adapter is not ready: $e");
      return false;
    }
  }


  bool _scanRunning = false;

  /// Start scanning for Secure360 BLE devices.
  Future<void> startScan() async {
    try {
      final permissionGranted =
          await _requestBluetoothPermissions();

      if (!permissionGranted) {
        debugPrint(
          "❌ Bluetooth permissions not granted.",
        );
        return;
      }

      if (!await _ensureBluetoothReady()) {
        return;
      }

      if (_scanRunning) {
        await FlutterBluePlus.stopScan();
        _scanRunning = false;
      }

      debugPrint(
        "🔍 Scanning for $deviceName...",
      );

      _scanRunning = true;

      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 8),
      );

      debugPrint(
        "🔍 BLE scan started.",
      );
    } catch (e) {
      _scanRunning = false;

      debugPrint(
        "❌ BLE scan failed: $e",
      );
    }
  }

  /// Stop BLE scanning.
  Future<void> stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}

    _scanRunning = false;
  }

  /// Raw scan results.
  Stream<List<ScanResult>> get scanResults =>
      FlutterBluePlus.scanResults;

  /// Convenience stream containing only Secure360 devices.
  Stream<List<BluetoothDevice>> scanDevices() {
    return FlutterBluePlus.scanResults.map(
      (results) {
        final Map<String, BluetoothDevice>
            uniqueDevices = {};

        for (final result in results) {
          final device =
              result.device;

          final name =
              device.platformName.isNotEmpty
                  ? device.platformName
                  : device.advName;

          if (name == deviceName) {
            uniqueDevices[
                device.remoteId.str] = device;
          }
        }

        return uniqueDevices.values.toList();
      },
    );
  }

  // ============================================================
  // BLUETOOTH PERMISSIONS
  // ============================================================

  Future<bool>
      _requestBluetoothPermissions() async {

    if (!Platform.isAndroid) {
      return true;
    }

    try {
      final scanPermission =
          await Permission.bluetoothScan.request();

      final connectPermission =
          await Permission.bluetoothConnect.request();

      if (scanPermission.isGranted &&
          connectPermission.isGranted) {
        return true;
      }

      // Android 11 and lower may use location
      // permission for BLE scanning.
      final locationPermission =
          await Permission.locationWhenInUse.request();

      if (locationPermission.isGranted) {
        return true;
      }

      debugPrint(
        "Bluetooth permission status:"
        " scan=$scanPermission,"
        " connect=$connectPermission,"
        " location=$locationPermission",
      );

      return false;
    } catch (e) {
      debugPrint(
        "❌ Permission request failed: $e",
      );

      return false;
    }
  }

  // ============================================================
  // CONNECT
  // ============================================================

  Future<bool> connect(
    BluetoothDevice device,
  ) async {

    if (!await _ensureBluetoothReady()) {
      connectionStatus.value = "DISCONNECTED";
      return false;
    }

    try {
      await stopScan();
    } catch (_) {}

    connectedDevice = device;
    connectedAddress = device.remoteId.str;
    _autoReconnectEnabled = true;

    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    return await _connectInternal(
      device,
      isReconnect: false,
    );
  }

  // ============================================================
  // INTERNAL CONNECT
  // ============================================================

  Future<bool> _connectInternal(
    BluetoothDevice device, {
    required bool isReconnect,
    bool scheduleReconnectOnFailure = true,
  }) async {

    if (_reconnectInProgress) {
      return false;
    }

    _reconnectInProgress =
        true;

    connectionStatus.value =
        isReconnect
            ? "RECONNECTING"
            : "CONNECTING";

    debugPrint(
      isReconnect
          ? "🔄 Reconnecting to Secure360 BLE..."
          : "🔵 Connecting to Secure360 BLE...",
    );

    try {

      // --------------------------------------------------------
      // CLEAN OLD BLE LISTENERS
      // --------------------------------------------------------

      await _notificationSubscription
          ?.cancel();

      _notificationSubscription =
          null;

      await _connectionStateSubscription
          ?.cancel();

      _connectionStateSubscription =
          null;

      _txCharacteristic = null;
      _rxCharacteristic = null;
      _inputBuffer = "";

      // --------------------------------------------------------
      // DISCONNECT OLD DEVICE IF NECESSARY
      // --------------------------------------------------------

      if (device.isConnected) {
        try {
          await device.disconnect();
        } catch (_) {}
      }

      // --------------------------------------------------------
      // CONNECTION STATE LISTENER
      // --------------------------------------------------------
      // Register before connect so an immediate disconnect cannot be missed.

      _connectionStateSubscription = device.connectionState.listen(
        (state) {
          debugPrint("BLE connection state: ${state.name}");

          if (state == BluetoothConnectionState.connected) {
            connectionStatus.value = "CONNECTED";
          } else if (state == BluetoothConnectionState.disconnected) {
            _handleUnexpectedDisconnect();
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          debugPrint("BLE connection-state error: $error");
        },
      );

      device.cancelWhenDisconnected(
        _connectionStateSubscription!,
        delayed: true,
        next: true,
      );

      // --------------------------------------------------------
      // CONNECT
      // --------------------------------------------------------

      await device.connect(
        license: License.nonprofit,
        timeout: connectTimeout,
        autoConnect: false,
      );

      connectedDevice = device;
      connectedAddress = device.remoteId.str;

      debugPrint("✅ BLE device connected.");

      // --------------------------------------------------------
      // DISCOVER SERVICES
      // --------------------------------------------------------

      debugPrint(
        "🔍 Discovering BLE services...",
      );

      final services =
          await device.discoverServices();

      debugPrint(
        "Found ${services.length} BLE services.",
      );

      BluetoothService?
          secureService;

      for (final service
          in services) {

        debugPrint(
          "SERVICE: ${service.uuid}",
        );

        if (service.uuid ==
            Guid(serviceUuid)) {

          secureService =
              service;

          debugPrint(
            "✅ Secure360 service found.",
          );
        }
      }

      if (secureService ==
          null) {

        throw Exception(
          "Secure360 BLE service not found.",
        );
      }

      // --------------------------------------------------------
      // FIND CHARACTERISTICS
      // --------------------------------------------------------

      for (final characteristic
          in secureService.characteristics) {

        debugPrint(
          "CHARACTERISTIC: "
          "${characteristic.uuid}",
        );

        if (characteristic.uuid ==
            Guid(txCharacteristicUuid)) {

          _txCharacteristic =
              characteristic;

          debugPrint(
            "✅ TX characteristic found.",
          );
        }

        if (characteristic.uuid ==
            Guid(rxCharacteristicUuid)) {

          _rxCharacteristic =
              characteristic;

          debugPrint(
            "✅ RX characteristic found.",
          );
        }
      }

      // --------------------------------------------------------
      // TX IS REQUIRED
      // --------------------------------------------------------

      if (_txCharacteristic ==
          null) {

        throw Exception(
          "Secure360 TX characteristic not found.",
        );
      }

      // --------------------------------------------------------
      // ENABLE NOTIFICATIONS
      // --------------------------------------------------------

      debugPrint("🔔 Enabling BLE notifications...");

      _notificationSubscription = _txCharacteristic!.onValueReceived.listen(
        (value) {
          final chunk = utf8.decode(value, allowMalformed: true);
          debugPrint("ESP32 BLE → Flutter: $chunk");
          _processIncomingData(chunk);
        },
        onError: (Object error, StackTrace stackTrace) {
          debugPrint("❌ BLE notification error: $error");
          _handleUnexpectedDisconnect();
        },
      );

      device.cancelWhenDisconnected(
        _notificationSubscription!,
      );

      await _txCharacteristic!.setNotifyValue(true);

      // --------------------------------------------------------
      // RESET GPS FOR NEW USER CONNECTION
      // --------------------------------------------------------

      gpsService.reset();
      await historyService.initialize();

      // Do not erase an active emergency
      // during automatic reconnect.
      if (!isReconnect) {
        emergencyStatus.value =
            "NORMAL";
      }

      // --------------------------------------------------------
      // CONNECTION READY
      // --------------------------------------------------------

      connectionStatus.value =
          "CONNECTED";

      _reconnectInProgress =
          false;

      debugPrint(
        "================================",
      );

      debugPrint(
        "✅ SECURE360 BLE CONNECTED",
      );

      debugPrint(
        "DEVICE: $deviceName",
      );

      debugPrint(
        "ADDRESS: ${device.remoteId.str}",
      );

      debugPrint(
        "NOTIFICATIONS: ENABLED",
      );

      debugPrint(
        "================================",
      );

      // --------------------------------------------------------
      // HANDSHAKE
      // --------------------------------------------------------
      //
      // The current Secure360 multi-device firmware exposes
      // the RX characteristic for Flutter commands.
      // --------------------------------------------------------

      if (_rxCharacteristic !=
          null) {

        await sendCommand(
          "HELLO_SECURE360",
        );

      } else {

        debugPrint(
          "ℹ️ RX characteristic not present; "
          "Flutter commands are unavailable.",
        );
      }

      return true;

    } catch (e) {

      debugPrint(
        "❌ Secure360 BLE connection failed:",
      );

      debugPrint("$e");

      await _cleanupBleConnection(
        disconnectDevice: false,
      );

      connectionStatus.value =
          isReconnect
              ? "RECONNECTING"
              : "DISCONNECTED";

      _reconnectInProgress =
          false;

      if (scheduleReconnectOnFailure &&
          _autoReconnectEnabled) {

        _scheduleReconnect();
      }

      return false;
    }
  }

  // ============================================================
  // SEND COMMAND
  // ============================================================

  Future<void> sendCommand(
    String command,
  ) async {

    final characteristic =
        _rxCharacteristic;

    if (characteristic ==
        null) {

      debugPrint(
        "⚠️ Cannot send command.",
      );

      debugPrint(
        "RX characteristic is not available.",
      );

      return;
    }

    try {
      final properties = characteristic.properties;
      final canWrite = properties.write || properties.writeWithoutResponse;

      if (!canWrite) {
        debugPrint("RX characteristic does not support writing.");
        return;
      }

      final bytes = utf8.encode("$command\n");
      final withoutResponse =
          !properties.write && properties.writeWithoutResponse;

      await characteristic.write(
        bytes,
        withoutResponse: withoutResponse,
      );

      debugPrint("Flutter → ESP32 BLE: $command");
    } catch (e) {

      debugPrint(
        "❌ BLE command failed: $e",
      );

      _handleUnexpectedDisconnect();
    }
  }

  // ============================================================
  // WOMEN SAFETY SOS
  // ============================================================

  Future<bool> triggerWomenSafetySOS() async {

    if (!isConnected) {

      debugPrint(
        "⚠️ Cannot trigger Women Safety SOS: "
        "ESP32 is not connected.",
      );

      return false;
    }

    final characteristic =
        _rxCharacteristic;

    if (characteristic == null) {

      debugPrint(
        "⚠️ Cannot trigger Women Safety SOS: "
        "RX characteristic is not available.",
      );

      return false;
    }

    // Set this BEFORE the command is sent because the ESP32
    // broadcasts the resulting emergency back to every client,
    // including the phone that initiated the SOS.
    localWomenSafetyTriggered.value =
        true;

    emergencyStatus.value =
        "WOMEN_SAFETY_EMERGENCY";

    try {
      final properties = characteristic.properties;
      final canWrite = properties.write || properties.writeWithoutResponse;

      if (!canWrite) {
        localWomenSafetyTriggered.value = false;
        emergencyStatus.value = "NORMAL";
        debugPrint("RX characteristic does not support writing.");
        return false;
      }

      final bytes = utf8.encode("SOS_ON\n");
      final withoutResponse =
          !properties.write && properties.writeWithoutResponse;

      await characteristic.write(
        bytes,
        withoutResponse: withoutResponse,
      );

      debugPrint("Flutter → ESP32 BLE: SOS_ON");

      _lastHistoryEntryId =
          await historyService.addEntry(
        type: "Women Safety SOS",
        status: "TRIGGERED",
        latitude: _hasUsableGPSLocation()
            ? gpsService.latitude
            : null,
        longitude: _hasUsableGPSLocation()
            ? gpsService.longitude
            : null,
        speed: _hasUsableGPSLocation()
            ? gpsService.speed
            : null,
        satellites: _hasUsableGPSLocation()
            ? gpsService.satellites
            : null,
        contactNumber: emergencyContactNumber,
      );

      _lastHistoryEventType = "Women Safety SOS";
      _lastHistoryEventTime = DateTime.now();

      return true;

    } catch (e) {

      localWomenSafetyTriggered.value =
          false;

      emergencyStatus.value =
          "NORMAL";

      debugPrint(
        "❌ Women Safety SOS failed: $e",
      );

      _handleUnexpectedDisconnect();

      return false;
    }
  }

  // ============================================================
  // PROCESS BLE DATA
  // ============================================================

  String _inputBuffer = "";

  void _processIncomingData(
    String chunk,
  ) {

    _inputBuffer +=
        chunk;

    // ----------------------------------------------------------
    // Process complete newline-delimited messages.
    // ----------------------------------------------------------

    while (
      _inputBuffer.contains('\n')
    ) {

      final newlineIndex =
          _inputBuffer.indexOf('\n');

      final line =
          _inputBuffer
              .substring(
                0,
                newlineIndex,
              )
              .trim();

      _inputBuffer =
          _inputBuffer.substring(
        newlineIndex + 1,
      );

      if (line.isEmpty) {
        continue;
      }

      unawaited(_processIncomingLine(line));
    }
  }

  // ============================================================
  // PROCESS ONE COMPLETE LINE
  // ============================================================

  Future<void> _processIncomingLine(
    String line,
  ) async {

    debugPrint(
      "ESP32 → Flutter: $line",
    );

    lastReceivedLine.value =
        line;

    // ----------------------------------------------------------
    // SECURE360 EVENT
    // ----------------------------------------------------------

    const eventPrefix =
        "SECURE360_EVENT|";

    if (line.startsWith(
      eventPrefix,
    )) {

      final event =
          line
              .substring(
                eventPrefix.length,
              )
              .trim();

      _handleEmergencyEvent(
        event,
      );

      return;
    }

    // ----------------------------------------------------------
    // HANDSHAKE / COMMAND RESPONSES
    // ----------------------------------------------------------

    if (line ==
        "ACK") {

      debugPrint(
        "✅ ESP32 ACK received.",
      );

      return;
    }

    if (line ==
        "WOMEN_SAFETY_ON_OK") {

      debugPrint(
        "🆘 ESP32 Women Safety SOS confirmed.",
      );

      return;
    }

    if (line ==
        "WOMEN_SAFETY_BUSY") {

      // The ESP32 rejected the request because another
      // emergency state is already active.
      localWomenSafetyTriggered.value =
          false;

      debugPrint(
        "⚠️ ESP32 Women Safety SOS rejected: busy.",
      );

      return;
    }

    if (line ==
        "PONG") {

      debugPrint(
        "🏓 ESP32 PONG received.",
      );

      return;
    }

    if (line ==
        "SOS_ON_OK") {

      debugPrint(
        "🆘 ESP32 SOS ON confirmed.",
      );

      return;
    }

    // ----------------------------------------------------------
    // GPS
    // ----------------------------------------------------------
    //
    // GPSService already understands the Secure360 GPS protocol.
    //
    // We pass each complete line to it exactly as before.
    // ----------------------------------------------------------

    gpsService.processChunk(
      "$line\n",
    );

    if (line == "END_GPS" &&
        _lastHistoryEntryId != null) {
      await historyService.updateLatestLocation(
        entryId: _lastHistoryEntryId!,
        latitude: _hasUsableGPSLocation()
            ? gpsService.latitude
            : null,
        longitude: _hasUsableGPSLocation()
            ? gpsService.longitude
            : null,
        speed: _hasUsableGPSLocation()
            ? gpsService.speed
            : null,
        satellites: _hasUsableGPSLocation()
            ? gpsService.satellites
            : null,
      );
    }
  }

  // ============================================================
  // HANDLE EMERGENCY EVENT
  // ============================================================

  void _handleEmergencyEvent(
    String event,
  ) {
    switch (event) {
      case "NORMAL":
        emergencyStatus.value = "NORMAL";
        localWomenSafetyTriggered.value = false;

        debugPrint(
          "🟢 SECURE360 SYSTEM NORMAL",
        );
        break;

      case "ACCIDENT_EMERGENCY":
        emergencyStatus.value = "ACCIDENT_EMERGENCY";

        debugPrint(
          "🚨 ACCIDENT EMERGENCY",
        );

        _recordEmergencyHistory(
          type: "Accident Emergency",
          status: "ACTIVE",
        );
        break;

      case "WOMEN_SAFETY_EMERGENCY":
        emergencyStatus.value =
            "WOMEN_SAFETY_EMERGENCY";

        debugPrint(
          "🆘 WOMEN SAFETY EMERGENCY",
        );

        // The initiating phone already recorded the SOS when
        // its SOS_ON write succeeded. The ESP32 then broadcasts
        // this same event back to every connected phone.
        // Therefore do not create a second history entry locally.
        final bool wasTriggeredLocally =
            localWomenSafetyTriggered.value;

        if (!wasTriggeredLocally) {
          _recordEmergencyHistory(
            type: "Women Safety SOS",
            status: "RECEIVED",
          );
        }
        break;

      case "ACCIDENT_CANCELLED":
        emergencyStatus.value =
            "ACCIDENT_CANCELLED";

        debugPrint(
          "🟢 ACCIDENT CANCELLED",
        );

        _recordEmergencyHistory(
          type: "Accident Cancelled",
          status: "COMPLETED",
        );
        break;

      case "ACCIDENT_NOT_BADLY_INJURED":
        emergencyStatus.value =
            "ACCIDENT_NOT_BADLY_INJURED";

        debugPrint(
          "🟢 ACCIDENT NOT BADLY INJURED",
        );

        _recordEmergencyHistory(
          type: "Not Badly Injured",
          status: "COMPLETED",
        );
        break;

      case "ACCIDENT_NO_RESPONSE":
        emergencyStatus.value =
            "ACCIDENT_NO_RESPONSE";

        debugPrint(
          "⚠️ ACCIDENT NO RESPONSE",
        );

        _recordEmergencyHistory(
          type: "No Response",
          status: "NO_RESPONSE",
        );
        break;

      default:
        debugPrint(
          "⚠️ Unknown Secure360 event: $event",
        );
        break;
    }
  }

  Future<void> _recordEmergencyHistory({
    required String type,
    required String status,
  }) async {
    final now = DateTime.now();

    // Prevent duplicate processing of the same broadcast/event.
    if (_lastHistoryEventType == type &&
        _lastHistoryEventTime != null &&
        now.difference(_lastHistoryEventTime!).inSeconds < 5) {
      return;
    }

    _lastHistoryEventType = type;
    _lastHistoryEventTime = now;

    _lastHistoryEntryId =
        await historyService.addEntry(
      type: type,
      status: status,
      latitude: _hasUsableGPSLocation()
          ? gpsService.latitude
          : null,
      longitude: _hasUsableGPSLocation()
          ? gpsService.longitude
          : null,
      speed: _hasUsableGPSLocation()
          ? gpsService.speed
          : null,
      satellites: _hasUsableGPSLocation()
          ? gpsService.satellites
          : null,
      contactNumber: emergencyContactNumber,
    );
  }

  // ============================================================
  // UNEXPECTED DISCONNECT
  // ============================================================

  void _handleUnexpectedDisconnect() {

    if (_reconnectInProgress) {
      return;
    }

    debugPrint(
      "⚠️ Secure360 BLE connection lost.",
    );

    _notificationSubscription
        ?.cancel();

    _notificationSubscription =
        null;

    _connectionStateSubscription
        ?.cancel();

    _connectionStateSubscription =
        null;

    _txCharacteristic =
        null;

    _rxCharacteristic =
        null;

    // IMPORTANT:
    // Keep the BluetoothDevice object after an UNEXPECTED disconnect.
    // FlutterBluePlus can use the same device object to reconnect.
    //
    // Do NOT set connectedDevice = null here.
    // Manual disconnect() handles clearing it separately.
    //
    // This was the main bug in the previous auto-reconnect logic:
    // _scheduleReconnect() required connectedDevice != null, but
    // _handleUnexpectedDisconnect() had already set it to null.
    // Therefore the reconnect timer could never be scheduled.

    // ----------------------------------------------------------
    // Automatic reconnect
    // ----------------------------------------------------------

    if (_autoReconnectEnabled &&
        connectedAddress != null) {

      connectionStatus.value =
          "RECONNECTING";

      _scheduleReconnect();

    } else {

      connectionStatus.value =
          "DISCONNECTED";
    }
  }

  // ============================================================
  // FIND SAVED DEVICE AGAIN
  // ============================================================

  Future<BluetoothDevice?> _findSavedDeviceByScan() async {
    final targetAddress = connectedAddress;
    if (targetAddress == null) return null;

    try {
      await stopScan();

      BluetoothDevice? found;
      final completer = Completer<BluetoothDevice?>();

      late final StreamSubscription<List<ScanResult>> subscription;
      subscription = FlutterBluePlus.scanResults.listen((results) {
        for (final result in results) {
          final device = result.device;
          final name = device.platformName.isNotEmpty
              ? device.platformName
              : device.advName;

          if (device.remoteId.str == targetAddress || name == deviceName) {
            found = device;
            if (!completer.isCompleted) {
              completer.complete(device);
            }
            break;
          }
        }
      });

      try {
        await FlutterBluePlus.startScan(
          withServices: <Guid>[Guid(serviceUuid)],
          timeout: const Duration(seconds: 8),
        );

        found = await completer.future.timeout(
          const Duration(seconds: 8),
          onTimeout: () => null,
        );
      } finally {
        await subscription.cancel();
        await stopScan();
      }

      if (found != null) {
        debugPrint("✅ Secure360 found again: ${found!.remoteId.str}");
      } else {
        debugPrint("⚠️ Secure360 reconnect scan found no device.");
      }

      return found;
    } catch (e) {
      try {
        await stopScan();
      } catch (_) {}
      debugPrint("⚠️ Secure360 reconnect scan failed: $e");
      return null;
    }
  }

  // ============================================================
  // RECONNECT
  // ============================================================

  void _scheduleReconnect() {

    if (!_autoReconnectEnabled) {
      return;
    }

    if (connectedAddress ==
        null) {
      return;
    }

    // Only one reconnect timer may exist at a time.
    if (_reconnectTimer !=
        null) {
      return;
    }

    // Keep the last BluetoothDevice object for the reconnect.
    final device =
        connectedDevice;

    if (device ==
        null) {
      debugPrint(
        "⚠️ Cannot schedule reconnect: "
        "no previous BluetoothDevice.",
      );

      connectionStatus.value =
          "DISCONNECTED";

      return;
    }

    debugPrint(
      "🔄 Reconnect attempt in "
      "${reconnectDelay.inSeconds} seconds...",
    );

    connectionStatus.value =
        "RECONNECTING";

    _reconnectTimer =
        Timer(
      reconnectDelay,
      () async {

        _reconnectTimer =
            null;

        if (!_autoReconnectEnabled) {
          return;
        }

        if (!await _ensureBluetoothReady()) {
          if (_autoReconnectEnabled) {
            _scheduleReconnect();
          }
          return;
        }

        // If another connection attempt has already started,
        // let that attempt finish instead of creating a second one.
        if (_reconnectInProgress) {
          _scheduleReconnect();
          return;
        }

        // First try the saved BluetoothDevice object.
        BluetoothDevice? reconnectDevice =
            connectedDevice;

        bool success = false;

        if (reconnectDevice != null) {

          success =
              await _connectInternal(
            reconnectDevice,
            isReconnect: true,
            scheduleReconnectOnFailure: false,
          );
        }

        // Some Android/BLE stacks keep a stale BluetoothDevice object
        // after a physical disconnect. In that case, scan for the same
        // remoteId and reconnect using the newly discovered object.
        if (!success &&
            _autoReconnectEnabled) {

          reconnectDevice =
              await _findSavedDeviceByScan();

          if (reconnectDevice != null) {

            connectedDevice =
                reconnectDevice;

            success =
                await _connectInternal(
              reconnectDevice,
              isReconnect: true,
              scheduleReconnectOnFailure: false,
            );
          }
        }

        if (success) {

          debugPrint(
            "✅ Automatic reconnect successful.",
          );

        } else if (_autoReconnectEnabled) {

          debugPrint(
            "⚠️ Automatic reconnect failed. "
            "Retrying...",
          );

          _scheduleReconnect();
        }
      },
    );
  }

  // ============================================================
  // DISCONNECT
  // ============================================================

  Future<void> disconnect() async {

    debugPrint(
      "🛑 Manual BLE disconnect requested.",
    );

    _autoReconnectEnabled =
        false;

    _reconnectTimer?.cancel();

    _reconnectTimer =
        null;

    final device =
        connectedDevice;

    await _cleanupBleConnection(
      disconnectDevice: true,
    );

    connectedDevice =
        null;

    connectedAddress =
        null;

    gpsService.reset();

    emergencyStatus.value =
        "NORMAL";

    localWomenSafetyTriggered.value =
        false;

    _lastHistoryEventType = null;
    _lastHistoryEventTime = null;
    _lastHistoryEntryId = null;

    connectionStatus.value =
        "DISCONNECTED";

    if (device != null) {
      debugPrint(
        "🔴 Secure360 BLE disconnected.",
      );
    }
  }

  // ============================================================
  // CLEANUP
  // ============================================================

  Future<void>
      _cleanupBleConnection({
    required bool disconnectDevice,
  }) async {

    try {
      await _notificationSubscription
          ?.cancel();
    } catch (_) {}

    _notificationSubscription =
        null;

    try {
      await _connectionStateSubscription
          ?.cancel();
    } catch (_) {}

    _connectionStateSubscription =
        null;

    _txCharacteristic =
        null;

    _rxCharacteristic =
        null;

    final device =
        connectedDevice;

    if (disconnectDevice &&
        device != null) {

      try {
        await device.disconnect();
      } catch (_) {}
    }

    if (disconnectDevice) {
      connectedDevice =
          null;
    }

    _inputBuffer =
        "";
  }

  // ============================================================
  // STATUS
  // ============================================================

  bool get isConnected =>
      connectedDevice != null &&
      connectedDevice!.isConnected &&
      connectionStatus.value ==
          "CONNECTED";

  String? get connectedDeviceAddress =>
      connectedAddress;

  bool get autoReconnectEnabled =>
      _autoReconnectEnabled;

  bool get reconnectInProgress =>
      _reconnectInProgress;

  bool get reconnectScheduled =>
      _reconnectTimer != null;

  // ============================================================
  // CLEANUP
  // ============================================================

  Future<void> dispose() async {

    _autoReconnectEnabled =
        false;

    _reconnectTimer?.cancel();

    _reconnectTimer =
        null;

    await _cleanupBleConnection(
      disconnectDevice: true,
    );

    connectedDevice =
        null;

    connectedAddress =
        null;

    connectionStatus.value =
        "DISCONNECTED";
  }
}