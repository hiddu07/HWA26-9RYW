# Secure360 – AI-Powered Personal Safety and Accident Detection System

---

## 1. Project Overview

Secure360 is an AI-powered personal safety and accident detection system designed to improve emergency response and personal security.

The system combines a Flutter mobile application, ESP32-based hardware, motion sensors, GPS technology and an Edge Impulse machine learning model to identify potential emergency situations and support faster emergency communication.

Our goal is to develop an integrated safety solution that can assist users during accidents and personal safety emergencies.

## 2. Problem Statement

Road accidents and personal safety emergencies can occur unexpectedly. Delays in identifying incidents and communicating emergency information can make it difficult for people to receive timely assistance.

Secure360 aims to address these challenges through automated incident detection, location sharing and emergency alert mechanisms.

## 3. Proposed Solution

Secure360 integrates hardware and software components to provide an emergency detection and response system.

The system includes:

- A mobile application developed using Flutter.
- ESP32-based hardware for sensor data collection.
- MPU6500 motion sensor for acceleration and gyroscope measurements.
- GPS module for geographical location information.
- Edge Impulse AI model for motion classification.
- Emergency alert and SOS functionality.

## 4. Key Technologies

| Component            | Technology                 |
| -------------------- | -------------------------- |
| Mobile application   | Flutter                    |
| Programming language | Dart                       |
| Hardware controller  | ESP32                      |
| Motion sensor        | MPU6500                    |
| GPS                  | GPS module                 |
| Machine learning     | Edge Impulse               |
| Communication        | Bluetooth Low Energy (BLE) |
| Audio alerts         | DFPlayer Mini              |

## 5. System Architecture

Secure360 consists of three major components:

### A. Mobile Application

The Flutter application provides the user interface and emergency-related features. It is designed to communicate with the ESP32 hardware and display relevant safety information.

### B. Hardware System

The ESP32 collects motion information from the MPU6500 sensor and obtains geographical information through the GPS module.

### C. AI-Based Classification

The Edge Impulse model classifies motion data into the trained categories:

- Fall
- Stand

The classification output is used as one input to the incident verification process.

**Note:** The current model uses Fall/Stand classes and should not be interpreted as a fully validated motorcycle accident classifier.

## 6. Emergency Detection Workflow

The intended detection workflow is:

1. The ESP32 collects motion sensor data.
2. Potential high-impact events are identified using sensor thresholds.
3. The Edge Impulse model analyses motion data.
4. A verification period is used to assess whether the situation requires an emergency response.
5. Emergency handling can proceed through the configured application and hardware communication mechanisms.

The system also provides a manual SOS mechanism for emergency situations.

## 7. Hardware Requirements

- ESP32 development board
- MPU6500 motion sensor
- GPS module
- DFPlayer Mini audio module
- Push button
- Connecting wires
- Suitable power supply

Hardware connections must be configured according to the selected ESP32 board and firmware pin assignments.

## 8. Software Requirements

- Flutter SDK
- Dart SDK
- Android Studio or Visual Studio Code
- Arduino IDE
- ESP32 Arduino board package
- Required Arduino libraries
- Edge Impulse generated C++ library

## 9. Project Structure

```text
Secure_360/
│
├── flutter_app/
│   ├── lib/
│   │   ├── core/
│   │   ├── models/
│   │   ├── screens/
│   │   ├── services/
│   │   └── widgets/
│   ├── android/
│   ├── ios/
│   ├── pubspec.yaml
│   └── README.md
│
├── esp32_firmware/
│   ├── Secure360_ESP32_AI/
│   └── libraries/
│
├── documentation/
│
├── screenshots/
│
└── README.md
```

## 10. Running the Flutter Application

1. Install Flutter SDK.
2. Clone the repository.
3. Open the Flutter project directory.
4. Install dependencies:

```bash
flutter pub get
```

5. Check connected devices:

```bash
flutter devices
```

6. Run the application:

```bash
flutter run
```

## 11. ESP32 Firmware Setup

1. Install Arduino IDE.
2. Install the ESP32 board package.
3. Install the required sensor, GPS and audio libraries.
4. Add the included Edge Impulse library.
5. Open the Secure360 ESP32 firmware.
6. Select the correct ESP32 board and port.
7. Configure the hardware connections.
8. Compile and upload the firmware.

## 12. Project Objectives

- Develop an integrated personal safety solution.
- Identify potential emergency situations using motion sensors.
- Apply machine learning to motion classification.
- Support location-based emergency information.
- Enable communication between hardware and the mobile application.
- Reduce unnecessary emergency alerts through verification.

## 13. Future Enhancements

- Improved accident-specific AI classification.
- Enhanced nearby-helper response network.
- Emergency response tracking.
- Improved location-sharing mechanisms.
- Additional testing with real-world accident and non-accident motion data.

### Evidence & Verification Links

- **GitHub Repository:** https://github.com/hiddu07/Secure_360
- **Edge Impulse Project:** https://studio.edgeimpulse.com/studio/1197389
- **AI Model:** Edge Impulse – Secure360, Deployment Version 8.
- **Flutter Source Code:** https://github.com/hiddu07/Secure_360/tree/main/flutter_app
- **ESP32 Firmware:** https://github.com/hiddu07/Secure_360/tree/main/esp32_firmware
---

**Secure360 – Making Personal Safety Smarter Through AI and Technology.**
