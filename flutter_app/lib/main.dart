import 'package:flutter/material.dart';
import 'core/app.dart';
import 'core/services/permission_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await PermissionService.requestPermissions();

  runApp(const Secure360App());
}