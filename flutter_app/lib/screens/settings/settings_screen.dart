import 'package:flutter/material.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: const [

            Text(
              "Settings",
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.bold,
              ),
            ),

            SizedBox(height: 20),

            ListTile(
              leading: Icon(Icons.bluetooth),
              title: Text("Bluetooth Settings"),
            ),

            Divider(),

            ListTile(
              leading: Icon(Icons.location_on),
              title: Text("Location Permission"),
            ),

            Divider(),

            ListTile(
              leading: Icon(Icons.notifications),
              title: Text("Notifications"),
            ),

            Divider(),

            ListTile(
              leading: Icon(Icons.info),
              title: Text("About Secure360"),
            ),
          ],
        ),
      ),
    );
  }
}