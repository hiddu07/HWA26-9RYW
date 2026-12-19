import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/history_service.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() =>
      _HistoryScreenState();
}

class _HistoryScreenState
    extends State<HistoryScreen> {
  final EmergencyHistoryService historyService =
      EmergencyHistoryService.instance;

  @override
  void initState() {
    super.initState();
    historyService.initialize();
  }

  String _formatDate(DateTime value) {
    final local = value.toLocal();

    String twoDigits(int number) =>
        number.toString().padLeft(2, "0");

    return "${twoDigits(local.day)}/"
        "${twoDigits(local.month)}/"
        "${local.year}";
  }

  String _formatTime(DateTime value) {
    final local = value.toLocal();

    final hour = local.hour % 12 == 0
        ? 12
        : local.hour % 12;

    final minute =
        local.minute.toString().padLeft(2, "0");

    final period =
        local.hour >= 12 ? "PM" : "AM";

    return "$hour:$minute $period";
  }

  IconData _iconFor(String type) {
    switch (type) {
      case "Women Safety SOS":
        return Icons.health_and_safety;
      case "Accident Emergency":
        return Icons.warning_rounded;
      case "Accident Cancelled":
        return Icons.verified_user;
      case "Not Badly Injured":
        return Icons.check_circle;
      case "No Response":
        return Icons.warning_amber_rounded;
      default:
        return Icons.history;
    }
  }

  Color _colorFor(String type) {
    switch (type) {
      case "Women Safety SOS":
      case "Accident Emergency":
      case "No Response":
        return Colors.red;
      case "Accident Cancelled":
      case "Not Badly Injured":
        return Colors.green;
      default:
        return Colors.blueGrey;
    }
  }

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

  Widget _infoRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 21),
          const SizedBox(width: 8),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: DefaultTextStyle.of(context)
                    .style,
                children: [
                  TextSpan(
                    text: "$label: ",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextSpan(text: value),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: AnimatedBuilder(
        animation: historyService,
        builder: (context, _) {
          final entries = historyService.entries;

          return Scaffold(
            appBar: AppBar(
              title: const Text("Emergency History"),
              actions: [
                if (entries.isNotEmpty)
                  IconButton(
                    tooltip: "Clear history",
                    icon: const Icon(
                      Icons.delete_outline,
                    ),
                    onPressed: () async {
                      final shouldClear =
                          await showDialog<bool>(
                        context: context,
                        builder: (dialogContext) {
                          return AlertDialog(
                            title: const Text(
                              "Clear history?",
                            ),
                            content: const Text(
                              "All saved emergency history "
                              "will be removed.",
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(
                                  dialogContext,
                                  false,
                                ),
                                child:
                                    const Text("CANCEL"),
                              ),
                              FilledButton(
                                onPressed: () =>
                                    Navigator.pop(
                                  dialogContext,
                                  true,
                                ),
                                child:
                                    const Text("CLEAR"),
                              ),
                            ],
                          );
                        },
                      );

                      if (shouldClear == true) {
                        await historyService.clearHistory();
                      }
                    },
                  ),
              ],
            ),
            body: entries.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(30),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.history,
                            size: 70,
                            color: Colors.grey,
                          ),
                          SizedBox(height: 16),
                          Text(
                            "No emergency history",
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 8),
                          Text(
                            "Secure360 emergency events "
                            "will appear here.",
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final color =
                          _colorFor(entry.type);

                      return Card(
                        elevation: 2,
                        child: Padding(
                          padding:
                              const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor:
                                        color.withValues(
                                      alpha: 0.12,
                                    ),
                                    child: Icon(
                                      _iconFor(entry.type),
                                      color: color,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      entry.type,
                                      style:
                                          const TextStyle(
                                        fontSize: 18,
                                        fontWeight:
                                            FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              _infoRow(
                                icon:
                                    Icons.calendar_today,
                                label: "Date",
                                value:
                                    _formatDate(
                                  entry.timestamp,
                                ),
                              ),
                              _infoRow(
                                icon: Icons.access_time,
                                label: "Time",
                                value:
                                    _formatTime(
                                  entry.timestamp,
                                ),
                              ),
                              _infoRow(
                                icon: Icons.info_outline,
                                label: "Status",
                                value: entry.status,
                              ),
                              _infoRow(
                                icon: Icons.phone,
                                label:
                                    "Emergency Contact",
                                value:
                                    entry.contactNumber
                                                ?.trim()
                                                .isNotEmpty ==
                                            true
                                        ? entry.contactNumber!
                                        : "Not configured",
                              ),
                              const Divider(height: 20),
                              Row(
                                children: const [
                                  Icon(
                                    Icons.location_on,
                                    size: 24,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    "Emergency Location",
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight:
                                          FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (entry.hasValidLocation) ...[
                                _infoRow(
                                  icon: Icons.location_on,
                                  label: "Latitude",
                                  value:
                                      entry.latitude!
                                          .toStringAsFixed(6),
                                ),
                                _infoRow(
                                  icon: Icons.location_on,
                                  label: "Longitude",
                                  value:
                                      entry.longitude!
                                          .toStringAsFixed(6),
                                ),
                                const SizedBox(height: 4),
                                SizedBox(
                                  width: double.infinity,
                                  child:
                                      ElevatedButton.icon(
                                    onPressed: () =>
                                        _openGoogleMaps(
                                      entry.latitude!,
                                      entry.longitude!,
                                    ),
                                    icon: const Icon(
                                      Icons.map,
                                    ),
                                    label: const Text(
                                      "OPEN IN GOOGLE MAPS",
                                    ),
                                  ),
                                ),
                              ] else
                                const Text(
                                  "GPS location unavailable",
                                ),
                              if (entry.speed != null) ...[
                                const SizedBox(height: 12),
                                _infoRow(
                                  icon: Icons.speed,
                                  label: "Speed",
                                  value:
                                      "${entry.speed!.toStringAsFixed(2)} km/h",
                                ),
                              ],
                              if (entry.satellites != null)
                                _infoRow(
                                  icon:
                                      Icons.satellite_alt,
                                  label: "Satellites",
                                  value:
                                      "${entry.satellites}",
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          );
        },
      ),
    );
  }
}
