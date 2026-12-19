import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/bluetooth/bluetooth_service.dart';
import '../../services/gps/gps_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
  });

  @override
  State<HomeScreen> createState() =>
      _HomeScreenState();
}

class _HomeScreenState
    extends State<HomeScreen> {

  final SecureBluetoothService
      bluetoothService =
      SecureBluetoothService.instance;

  final GPSService gpsService =
      GPSService.instance;

  Future<void> _openGoogleMaps(
    double latitude,
    double longitude,
  ) async {
    final uri = Uri.parse(
      "https://www.google.com/maps/search/"
      "?api=1&query=$latitude,$longitude",
    );

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              "Unable to open Google Maps.",
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint(
        "Google Maps launch failed: $e",
      );

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Unable to open Google Maps.",
          ),
        ),
      );
    }
  }


  @override
  Widget build(
    BuildContext context,
  ) {
    return SafeArea(
      child: Padding(
        padding:
            const EdgeInsets.all(20),
        child: ListView(
          children: [

            // =================================================
            // TITLE
            // =================================================

            const Text(
              "Secure360",
              style: TextStyle(
                fontSize: 32,
                fontWeight:
                    FontWeight.bold,
              ),
            ),

            const SizedBox(
              height: 25,
            ),

            // =================================================
            // BLUETOOTH STATUS
            // =================================================

            ValueListenableBuilder<String>(
              valueListenable:
                  bluetoothService
                      .connectionStatus,

              builder:
                  (
                context,
                status,
                _,
              ) {

                final bool connected =
                    status ==
                        "CONNECTED";

                final bool reconnecting =
                    status ==
                            "CONNECTING" ||
                        status ==
                            "RECONNECTING";

                return Card(
                  child: ListTile(

                    leading:
                        Icon(
                      connected
                          ? Icons
                              .bluetooth_connected
                          : reconnecting
                              ? Icons
                                  .bluetooth_searching
                              : Icons
                                  .bluetooth_disabled,

                      color:
                          connected
                              ? Colors.green
                              : reconnecting
                                  ? Colors.orange
                                  : Colors.red,

                      size: 30,
                    ),

                    title:
                        const Text(
                      "YOUR STATUS",
                    ),

                    subtitle:
                        Text(
                      connected
                          ? "Registered"
                          : reconnecting
                              ? "Waiting..."
                              : "Not Registered",
                    ),
                  ),
                );
              },
            ),

            const SizedBox(
              height: 20,
            ),

            // =================================================
            // EMERGENCY STATUS
            // =================================================

            ValueListenableBuilder<String>(
              valueListenable:
                  bluetoothService
                      .emergencyStatus,

              builder:
                  (
                context,
                status,
                _,
              ) {

                // =============================================
                // ACTIVE EMERGENCIES
                // =============================================

                final bool activeEmergency =
                    status ==
                            "ACCIDENT_EMERGENCY" ||
                        status ==
                            "WOMEN_SAFETY_EMERGENCY";

                // =============================================
                // RECOVERY / FINISHED STATES
                // =============================================

                final bool recoveryState =
                    status ==
                            "ACCIDENT_CANCELLED" ||
                        status ==
                            "ACCIDENT_NOT_BADLY_INJURED" ||
                        status ==
                            "ACCIDENT_NO_RESPONSE";

                IconData icon;
                Color color;
                String title;
                String subtitle;

                switch (status) {

                  // =========================================
                  // ACCIDENT EMERGENCY
                  // =========================================

                  case "ACCIDENT_EMERGENCY":

                    icon =
                        Icons
                            .warning_rounded;

                    color =
                        Colors.red;

                    title =
                        "ACCIDENT EMERGENCY";

                    subtitle =
                        "Accident confirmed. Emergency assistance may be required.";

                    break;

                  // =========================================
                  // WOMEN SAFETY
                  // =========================================

                  case "WOMEN_SAFETY_EMERGENCY":

                    icon =
                        Icons
                            .health_and_safety;

                    color =
                        Colors.red;

                    final bool triggeredLocally =
                        bluetoothService
                            .localWomenSafetyTriggered
                            .value;

                    if (triggeredLocally) {

                      title =
                          "WOMEN SAFETY SOS TRIGGERED";

                      subtitle =
                          "Women Safety emergency has been triggered from this device.";

                    } else {

                      title =
                          "WOMEN SAFETY EMERGENCY";

                      subtitle =
                          "Safety emergency activated.";
                    }

                    break;

                  // =========================================
                  // ACCIDENT CANCELLED
                  // =========================================

                  case "ACCIDENT_CANCELLED":

                    icon =
                        Icons
                            .verified_user;

                    color =
                        Colors.green;

                    title =
                        "ACCIDENT CANCELLED";

                    subtitle =
                        "Movement was detected during verification.";

                    break;

                  // =========================================
                  // NOT BADLY INJURED
                  // =========================================

                  case "ACCIDENT_NOT_BADLY_INJURED":

                    icon =
                        Icons
                            .check_circle;

                    color =
                        Colors.green;

                    title =
                        "NOT BADLY INJURED";

                    subtitle =
                        "The person confirmed that further emergency assistance is not required.";

                    break;

                  // =========================================
                  // NO RESPONSE
                  // =========================================

                  case "ACCIDENT_NO_RESPONSE":

                    icon =
                        Icons
                            .warning_amber_rounded;

                    color =
                        Colors.orange;

                    title =
                        "NO RESPONSE";

                    subtitle =
                        "No response was received during the emergency window.";

                    break;

                  // =========================================
                  // NORMAL
                  // =========================================

                  case "NORMAL":
                  default:

                    icon =
                        Icons
                            .verified_user;

                    color =
                        Colors.green;

                    title =
                        "SYSTEM NORMAL";

                    subtitle =
                        "Secure360 is ready for another emergency.";

                    break;
                }

                return Card(

                  elevation:
                      activeEmergency
                          ? 8
                          : 2,

                  child:
                      Padding(
                    padding:
                        const EdgeInsets.all(
                      18,
                    ),

                    child:
                        Column(
                      children: [

                        // -------------------------------------
                        // ICON
                        // -------------------------------------

                        Icon(
                          icon,
                          color:
                              color,
                          size:
                              55,
                        ),

                        const SizedBox(
                          height: 10,
                        ),

                        // -------------------------------------
                        // TITLE
                        // -------------------------------------

                        Text(
                          title,

                          textAlign:
                              TextAlign.center,

                          style:
                              TextStyle(
                            fontSize:
                                22,

                            fontWeight:
                                FontWeight.bold,

                            color:
                                color,
                          ),
                        ),

                        const SizedBox(
                          height: 8,
                        ),

                        // -------------------------------------
                        // DESCRIPTION
                        // -------------------------------------

                        Text(
                          subtitle,

                          textAlign:
                              TextAlign.center,

                          style:
                              const TextStyle(
                            fontSize:
                                15,
                          ),
                        ),

                        // =====================================
                        // GPS + CONTACT
                        //
                        // ONLY ACTIVE EMERGENCIES
                        // =====================================

                        if (activeEmergency) ...[

                          const SizedBox(
                            height: 18,
                          ),

                          const Divider(),

                          const SizedBox(
                            height: 15,
                          ),

                          // -----------------------------------
                          // LOCATION
                          // -----------------------------------

                          Row(
                            children:
                                const [

                              Icon(
                                Icons
                                    .location_on,
                                size:
                                    25,
                              ),

                              SizedBox(
                                width:
                                    8,
                              ),

                              Text(
                                "Emergency Location",

                                style:
                                    TextStyle(
                                  fontSize:
                                      18,

                                  fontWeight:
                                      FontWeight
                                          .bold,
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(
                            height: 12,
                          ),

                          // -----------------------------------
                          // GPS SNAPSHOT
                          // -----------------------------------

                          AnimatedBuilder(
                            animation:
                                gpsService,

                            builder:
                                (
                              context,
                              _,
                            ) {

                              return Column(

                                crossAxisAlignment:
                                    CrossAxisAlignment
                                        .start,

                                children: [

                                  Text(
                                    "GPS Status : "
                                    "${gpsService.status}",
                                  ),

                                  const SizedBox(
                                    height: 7,
                                  ),

                                  Text(
                                    "Latitude : "
                                    "${gpsService.latitude.toStringAsFixed(6)}",
                                  ),

                                  const SizedBox(
                                    height: 7,
                                  ),

                                  Text(
                                    "Longitude : "
                                    "${gpsService.longitude.toStringAsFixed(6)}",
                                  ),

                                  const SizedBox(
                                    height: 7,
                                  ),

                                  Text(
                                    "Speed : "
                                    "${gpsService.speed.toStringAsFixed(2)} km/h",
                                  ),

                                  const SizedBox(
                                    height: 7,
                                  ),

                                  Text(
                                    "Altitude : "
                                    "${gpsService.altitude.toStringAsFixed(2)} m",
                                  ),

                                  const SizedBox(
                                    height: 7,
                                  ),

                                  Text(
                                    "Satellites : "
                                    "${gpsService.satellites}",
                                  ),

                                  if (gpsService.latitude != 0.0 &&
                                      gpsService.longitude != 0.0) ...[
                                    const SizedBox(
                                      height: 14,
                                    ),

                                    SizedBox(
                                      width:
                                          double.infinity,

                                      child:
                                          ElevatedButton.icon(
                                        onPressed: () =>
                                            _openGoogleMaps(
                                          gpsService.latitude,
                                          gpsService.longitude,
                                        ),

                                        icon:
                                            const Icon(
                                          Icons.map,
                                        ),

                                        label:
                                            const Text(
                                          "OPEN IN GOOGLE MAPS",
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),

                          const SizedBox(
                            height: 18,
                          ),

                          // -----------------------------------
                          // EMERGENCY CONTACT
                          // -----------------------------------

                          Row(
                            children:
                                const [

                              Icon(
                                Icons.phone,
                                size:
                                    25,
                              ),

                              SizedBox(
                                width:
                                    8,
                              ),

                              Text(
                                "Emergency Contact",

                                style:
                                    TextStyle(
                                  fontSize:
                                      18,

                                  fontWeight:
                                      FontWeight
                                          .bold,
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(
                            height: 8,
                          ),

                          Align(
                            alignment:
                                Alignment
                                    .centerLeft,

                            child:
                                Text(
                              bluetoothService
                                  .emergencyContactNumber,

                              style:
                                  const TextStyle(
                                fontSize:
                                    16,
                              ),
                            ),
                          ),
                        ],

                        // =====================================
                        // FINISHED ACCIDENT STATES
                        // =====================================

                        if (recoveryState) ...[

                          const SizedBox(
                            height: 12,
                          ),

                          const Text(
                            "Emergency details are not shown for this state.",

                            textAlign:
                                TextAlign.center,

                            style:
                                TextStyle(
                              fontSize:
                                  13,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),

            const SizedBox(
              height: 25,
            ),

            // =================================================
            // SOS BUTTON
            // =================================================

            SizedBox(
              height: 60,

              child:
                  ElevatedButton.icon(

                style:
                    ElevatedButton.styleFrom(
                  backgroundColor:
                      Colors.red,

                  foregroundColor:
                      Colors.white,
                ),

                onPressed: () async {

                  if (!bluetoothService
                      .isConnected) {

                    ScaffoldMessenger
                        .of(context)
                        .showSnackBar(
                      const SnackBar(
                        content:
                            Text(
                          "ESP32 is not connected.",
                        ),
                      ),
                    );

                    return;
                  }

                  final bool sent =
                      await bluetoothService
                          .triggerWomenSafetySOS();

                  if (!mounted) {
                    return;
                  }

                  if (!sent) {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          "Unable to send Women Safety SOS.",
                        ),
                      ),
                    );
                  }
                },

                icon:
                    const Icon(
                  Icons.warning,
                ),

                label:
                    const Text(
                  "SEND SOS",

                  style:
                      TextStyle(
                    fontSize:
                        20,
                  ),
                ),
              ),
            ),

            const SizedBox(
              height: 30,
            ),

            // =================================================
            // QUICK ACTIONS
            // =================================================

            const Text(
              "Quick Actions",

              style:
                  TextStyle(
                fontSize:
                    22,

                fontWeight:
                    FontWeight.bold,
              ),
            ),

            const SizedBox(
              height: 20,
            ),

            Row(
              mainAxisAlignment:
                  MainAxisAlignment
                      .spaceEvenly,

              children:
                  const [

                Icon(
                  Icons.contacts,
                  size:
                      40,
                ),

                Icon(
                  Icons.memory,
                  size:
                      40,
                ),

                Icon(
                  Icons.settings,
                  size:
                      40,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}