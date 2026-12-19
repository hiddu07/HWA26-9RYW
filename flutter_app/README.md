# Secure360 – Flutter Mobile Application

## 1. Overview

The Secure360 mobile application is the software interface of the Secure360 AI-powered personal safety and accident detection system.

Developed using Flutter and Dart, the application is designed to provide users with access to safety features, emergency information, device communication and location-related services.

## 2. Technologies Used

| Technology | Purpose |
|---|---|
| Flutter | Cross-platform application development |
| Dart | Application programming language |
| Android | Mobile application platform |
| Bluetooth Low Energy (BLE) | ESP32 communication |
| GPS | Location-related services |

## 3. Application Features

The application source code includes modules for:

- Home screen and main navigation.
- Device management and communication.
- Emergency contacts management.
- GPS and location services.
- Emergency history.
- Application settings.
- About and information screens.

Feature availability depends on the implemented application functionality and connected hardware.

## 4. Project Structure

```text
flutter_app/
│
├── android/
├── ios/
├── linux/
├── macos/
├── web/
├── windows/
│
├── lib/
│   ├── core/
│   ├── models/
│   ├── screens/
│   │   ├── about/
│   │   ├── contacts/
│   │   ├── device/
│   │   ├── history/
│   │   ├── home/
│   │   ├── settings/
│   │   └── splash/
│   │
│   ├── services/
│   │   ├── bluetooth/
│   │   ├── gps/
│   │   ├── sim/
│   │   └── storage/
│   │
│   ├── widgets/
│   └── main.dart
│
├── test/
├── pubspec.yaml
├── pubspec.lock
└── README.md
```

## 5. Requirements

Before running the application, install:

- Flutter SDK
- Dart SDK
- Visual Studio Code or Android Studio
- Android SDK for Android development
- A compatible Android device or emulator

## 6. Installation and Setup

### Step 1: Open the Flutter project

Navigate to the `flutter_app` directory.

### Step 2: Install dependencies

Run:

```bash
flutter pub get
```

### Step 3: Check connected devices

```bash
flutter devices
```

### Step 4: Run the application

```bash
flutter run
```

## 7. Build APK

To generate an Android APK, execute:

```bash
flutter build apk --release
```

The generated APK will be available inside:

```text
build/app/outputs/flutter-apk/app-release.apk
```

## 8. Hardware Communication

The Secure360 mobile application is designed to communicate with the ESP32 hardware through Bluetooth Low Energy.

The hardware firmware and its AI model are maintained separately in the main repository under the `esp32_firmware` directory.

## 9. Testing

Application testing can include:

- Application launch and navigation.
- Screen functionality.
- Bluetooth communication.
- GPS service behaviour.
- Emergency contact management.
- Emergency history and storage.

Only verified test results should be reported as completed.

## 10. Related Resources

- **Main GitHub Repository:** https://github.com/hiddu07/Secure_360
- **ESP32 Firmware:** https://github.com/hiddu07/Secure_360/tree/main/esp32_firmware
- **Edge Impulse Project:** https://studio.edgeimpulse.com/studio/1197389

---

**Secure360 – Making Personal Safety Smarter Through AI and Technology.**