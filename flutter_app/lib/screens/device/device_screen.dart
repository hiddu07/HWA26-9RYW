import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../services/bluetooth/bluetooth_service.dart';

class DeviceScreen extends StatefulWidget {
  const DeviceScreen({
    super.key,
  });

  @override
  State<DeviceScreen> createState() =>
      _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  final SecureBluetoothService bluetooth =
      SecureBluetoothService.instance;

  // =====================================================
  // PAIRED / DISCOVERED DEVICES
  // =====================================================

  final Map<String, BluetoothDevice> pairedDevices = {};
  final Map<String, BluetoothDevice> discoveredDevices = {};

  StreamSubscription<List<ScanResult>>?
      _scanSubscription;

  StreamSubscription<BluetoothAdapterState>?
      _adapterSubscription;

  bool loading = true;
  bool scanning = false;
  String? busyDeviceId;

  // =====================================================
  // INIT
  // =====================================================

  @override
  void initState() {
    super.initState();

    _listenForScanResults();
    _listenForAdapterState();

    loadDevices();
  }

  // =====================================================
  // LOAD PAIRED DEVICES
  // =====================================================

  Future<void> loadDevices() async {
    if (!mounted) return;

    setState(() {
      loading = true;
    });

    try {
      final bondedDevices =
          await FlutterBluePlus.bondedDevices;

      pairedDevices.clear();

      for (final device in bondedDevices) {
        final name = _deviceName(device);

        if (name == SecureBluetoothService.deviceName) {
          pairedDevices[device.remoteId.str] =
              device;
        }
      }

      // Keep the currently used Secure360 visible even
      // if Android's bonded-device list updates slowly.
      final current =
          bluetooth.connectedDevice;

      if (current != null) {
        pairedDevices[
            current.remoteId.str] = current;
      }
    } catch (e) {
      debugPrint(
        'Failed to get paired devices: $e',
      );
    }

    if (!mounted) return;

    setState(() {
      loading = false;
    });
  }

  // =====================================================
  // ADAPTER STATE
  // =====================================================

  void _listenForAdapterState() {
    _adapterSubscription?.cancel();

    _adapterSubscription =
        FlutterBluePlus.adapterState.listen(
      (state) {
        if (!mounted) return;

        if (state ==
            BluetoothAdapterState.off) {
          setState(() {
            scanning = false;
          });
        }
      },
    );
  }

  // =====================================================
  // SCAN RESULTS
  // =====================================================

  void _listenForScanResults() {
    _scanSubscription?.cancel();

    _scanSubscription =
        bluetooth.scanResults.listen(
      (results) {
        bool changed = false;

        for (final result in results) {
          final device = result.device;
          final name = _deviceName(device);

          if (name !=
              SecureBluetoothService.deviceName) {
            continue;
          }

          final id = device.remoteId.str;

          if (!discoveredDevices.containsKey(id)) {
            discoveredDevices[id] =
                device;
            changed = true;
          } else {
            discoveredDevices[id] =
                device;
          }
        }

        if (changed && mounted) {
          setState(() {});
        }
      },
      onError: (error) {
        debugPrint(
          'BLE scan error: $error',
        );
      },
    );
  }

  // =====================================================
  // SEARCH
  // =====================================================

  Future<void> searchDevices() async {
    if (scanning) return;

    if (!mounted) return;

    setState(() {
      scanning = true;
      discoveredDevices.clear();
    });

    try {
      await bluetooth.startScan();

      // The service itself uses an 8-second scan timeout.
      await Future.delayed(
        const Duration(seconds: 8),
      );
    } catch (e) {
      debugPrint(
        'BLE search failed: $e',
      );

      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(
          SnackBar(
            content: Text(
              'Search failed: $e',
            ),
          ),
        );
      }
    } finally {
      await stopSearch();
    }
  }

  Future<void> stopSearch() async {
    try {
      await bluetooth.stopScan();
    } catch (_) {}

    if (!mounted) {
      scanning = false;
      return;
    }

    setState(() {
      scanning = false;
    });
  }

  // =====================================================
  // CONNECT
  // =====================================================

  Future<void> connect(
    BluetoothDevice device,
  ) async {
    final id = device.remoteId.str;

    if (busyDeviceId != null) {
      return;
    }

    if (!mounted) return;

    setState(() {
      busyDeviceId = id;
    });

    try {
      await stopSearch();

      final success =
          await bluetooth.connect(device);

      if (success) {
        pairedDevices[id] = device;
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'Connected Successfully'
                : 'Connection Failed',
          ),
          backgroundColor:
              success
                  ? Colors.green
                  : Colors.red,
        ),
      );
    } catch (e) {
      debugPrint(
        'Connect error: $e',
      );

      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(
          SnackBar(
            content: Text(
              'Connection Failed: $e',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busyDeviceId = null;
        });
      }
    }
  }

  // =====================================================
  // PAIR + CONNECT
  // =====================================================

  Future<void> pairAndConnect(
    BluetoothDevice device,
  ) async {
    final id = device.remoteId.str;

    if (busyDeviceId != null) {
      return;
    }

    if (!mounted) return;

    setState(() {
      busyDeviceId = id;
    });

    try {
      await stopSearch();

      // Android bonding. If the device is already bonded,
      // createBond() is harmless on supported versions.
      try {
        await device.createBond();
      } catch (e) {
        debugPrint(
          'Bond request returned: $e',
        );
      }

      // Give Android time to update its bond state.
      await Future.delayed(
        const Duration(milliseconds: 500),
      );

      pairedDevices[id] = device;

      // Pairing and GATT connection are separate operations.
      // The SecureBluetoothService remains responsible for
      // the real BLE connection and auto-reconnect.
      final success =
          await bluetooth.connect(device);

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'Paired & Connected'
                : 'Paired, but connection failed',
          ),
          backgroundColor:
              success
                  ? Colors.green
                  : Colors.orange,
        ),
      );

      setState(() {});
    } catch (e) {
      debugPrint(
        'Pair/connect error: $e',
      );

      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(
          SnackBar(
            content: Text(
              'Pairing failed: $e',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busyDeviceId = null;
        });
      }
    }
  }

  // =====================================================
  // MANUAL DISCONNECT
  // =====================================================

  Future<void> disconnect() async {
    // IMPORTANT:
    // This calls the service's MANUAL disconnect().
    // The service disables auto-reconnect only here.
    //
    // An unexpected BLE disconnect is handled by
    // SecureBluetoothService itself and remains eligible
    // for the 1-second automatic reconnect.
    await bluetooth.disconnect();

    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(
      const SnackBar(
        content: Text(
          'Disconnected',
        ),
      ),
    );

    setState(() {});
  }

  // =====================================================
  // HELPERS
  // =====================================================

  String _deviceName(
    BluetoothDevice device,
  ) {
    if (device.platformName.isNotEmpty) {
      return device.platformName;
    }

    if (device.advName.isNotEmpty) {
      return device.advName;
    }

    return SecureBluetoothService.deviceName;
  }

  bool _isConnected(
    BluetoothDevice device,
  ) {
    return bluetooth.connectedDeviceAddress ==
        device.remoteId.str;
  }

  bool _isPaired(
    BluetoothDevice device,
  ) {
    return pairedDevices.containsKey(
      device.remoteId.str,
    );
  }

  // =====================================================
  // DEVICE CARD
  // =====================================================

  Widget _deviceCard(
    BluetoothDevice device, {
    required bool searchedDevice,
  }) {
    final id = device.remoteId.str;

    final connected = _isConnected(device);
    final busy = busyDeviceId == id;

    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
      child: ListTile(
        leading: const Icon(
          Icons.bluetooth,
          color: Colors.blue,
        ),
        title: Text(
          _deviceName(device),
        ),
        subtitle: Text(
          id,
        ),
        trailing: connected
            ? ElevatedButton(
                onPressed: busy
                    ? null
                    : disconnect,
                style:
                    ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                ),
                child: const Text(
                  'DISCONNECT',
                ),
              )
            : ElevatedButton(
                onPressed: busy
                    ? null
                    : searchedDevice &&
                            !_isPaired(device)
                        ? () =>
                            pairAndConnect(
                              device,
                            )
                        : () =>
                            connect(device),
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child:
                            CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      )
                    : Text(
                        searchedDevice &&
                                !_isPaired(
                                  device,
                                )
                            ? 'PAIR & CONNECT'
                            : 'CONNECT',
                      ),
              ),
      ),
    );
  }

  // =====================================================
  // BUILD
  // =====================================================

  @override
  Widget build(
    BuildContext context,
  ) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Bluetooth Devices',
        ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.refresh,
            ),
            onPressed:
                loading ? null : loadDevices,
          ),
        ],
      ),
      body: ValueListenableBuilder<String>(
        valueListenable:
            bluetooth.connectionStatus,
        builder: (
          context,
          status,
          _,
        ) {
          final connected =
              status == 'CONNECTED';

          final reconnecting =
              status == 'RECONNECTING' ||
              status == 'CONNECTING';

          return loading
              ? const Center(
                  child:
                      CircularProgressIndicator(),
                )
              : Column(
                  children: [
                    // =================================================
                    // SAME OLD STATUS BAR
                    // =================================================

                    Container(
                      width: double.infinity,
                      padding:
                          const EdgeInsets.all(15),
                      color: connected
                          ? Colors.green
                          : reconnecting
                              ? Colors.orange
                              : Colors.red,
                      child: Text(
                        connected
                            ? '🟢 Connected'
                            : reconnecting
                                ? '🟠 Reconnecting...'
                                : '🔴 Disconnected',
                        style:
                            const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight:
                              FontWeight.bold,
                        ),
                      ),
                    ),

                    Expanded(
                      child: ListView(
                        padding:
                            const EdgeInsets.only(
                          top: 0,
                          bottom: 20,
                        ),
                        children: [
                          // =========================================
                          // OLD PAIRED DEVICES SECTION
                          // =========================================

                          ...pairedDevices.values.map(
                            (device) =>
                                _deviceCard(
                              device,
                              searchedDevice: false,
                            ),
                          ),

                          if (pairedDevices.isEmpty)
                            const Padding(
                              padding:
                                  EdgeInsets.all(20),
                              child: Center(
                                child: Text(
                                  'No paired Secure360 device found.',
                                ),
                              ),
                            ),

                          // =========================================
                          // SEARCH AT BOTTOM
                          // =========================================

                          const Padding(
                            padding:
                                EdgeInsets.fromLTRB(
                              12,
                              20,
                              12,
                              8,
                            ),
                            child: Text(
                              'Search for Devices',
                              style:
                                  TextStyle(
                                fontSize: 18,
                                fontWeight:
                                    FontWeight.bold,
                              ),
                            ),
                          ),

                          Padding(
                            padding:
                                const EdgeInsets
                                    .symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            child:
                                ElevatedButton.icon(
                              onPressed:
                                  scanning
                                      ? stopSearch
                                      : searchDevices,
                              icon: Icon(
                                scanning
                                    ? Icons.stop
                                    : Icons.search,
                              ),
                              label: Text(
                                scanning
                                    ? 'STOP SEARCH'
                                    : 'SEARCH FOR DEVICES',
                              ),
                            ),
                          ),

                          if (scanning)
                            const Padding(
                              padding:
                                  EdgeInsets.all(10),
                              child: Center(
                                child: Row(
                                  mainAxisSize:
                                      MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 18,
                                      height: 18,
                                      child:
                                          CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    SizedBox(
                                      width: 10,
                                    ),
                                    Text(
                                      'Searching...',
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          ...discoveredDevices
                              .values
                              .map(
                            (device) =>
                                _deviceCard(
                              device,
                              searchedDevice: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
        },
      ),
    );
  }

  // =====================================================
  // DISPOSE
  // =====================================================

  @override
  void dispose() {
    _scanSubscription?.cancel();
    _adapterSubscription?.cancel();

    // NEVER disconnect here.
    //
    // If the ESP32 disconnects unexpectedly, the service
    // must remain alive so its 1-second auto-reconnect
    // can run.
    super.dispose();
  }
}
