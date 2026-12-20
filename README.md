# Secure360 – AI-Powered Personal Safety and Accident Detection System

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

The Edge Impulse model currently classifies motion data into the trained categories:

- Fall
- Stand

The classification output is used as one input to the incident verification process.

**Important:** The current model is an initial motion-classification model, not a fully validated motorcycle accident classifier.

## 6. Emergency Detection Workflow

The intended detection workflow is:

1. The ESP32 collects motion sensor data.
2. Potential high-impact events are identified using sensor thresholds.
3. The Edge Impulse model analyses motion data.
4. A verification period is used to assess whether the situation requires an emergency response.
5. Emergency handling proceeds through the configured application and hardware communication mechanisms.

The system also provides a manual SOS mechanism for emergency situations.

## 7. AI Model Development, Hackathon Constraints and Current Limitations

The Secure360 prototype was developed within a 48-hour hackathon environment. During this limited development period, our team focused on integrating the hardware, Flutter application, motion-sensor processing, Edge Impulse inference and emergency detection workflow.

Developing a reliable accident-classification model requires a sufficiently diverse and accurately labelled dataset containing real-world accident and non-accident motion patterns. Collecting, preparing, training and validating such a dataset requires considerably more time and testing than was available during the hackathon.

As a result, we implemented an initial Edge Impulse model using the available Fall and Stand motion classes.

To strengthen the detection approach, we designed a verification workflow that combines:

- Motion-sensor threshold detection.
- Edge Impulse AI-based motion classification.
- A time-based verification mechanism.
- Emergency confirmation logic before initiating the configured response.

**Our engineering approach:** Rather than claiming that a limited training dataset can provide fully reliable accident prediction, we have presented the current model honestly as an initial prototype and identified the additional training and validation required.

### Current Limitations

- The existing Fall/Stand model is not independently validated for motorcycle accident classification.
- More diverse real-world motion data is required.
- False-positive and false-negative rates require systematic measurement.
- Further testing is necessary across different riding conditions, device positions and accident-like scenarios.

### Future AI Improvements

- Collect and label diverse real-world accident and non-accident motion datasets.
- Train an accident-specific classification model.
- Evaluate precision, recall, F1-score and confusion matrix.
- Perform repeated testing under different operating conditions.
- Optimize inference performance for ESP32 hardware.

## 8. Hardware Requirements

- ESP32 development board
- MPU6500 motion sensor
- GPS module
- DFPlayer Mini audio module
- Push button
- Connecting wires
- Suitable power supply

Hardware connections must be configured according to the selected ESP32 board and firmware pin assignments.

## 9. Software Requirements

- Flutter SDK
- Dart SDK
- Android Studio or Visual Studio Code
- Arduino IDE
- ESP32 Arduino board package
- Required Arduino libraries
- Edge Impulse generated C++ library

## 10. Project Structure

```text
HWA26-9RYW/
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
└── README.md
```

## 11. Running the Flutter Application

1. Install Flutter SDK.
2. Clone the repository.
3. Open the Flutter project directory.
4. Install dependencies:

```bash
cd flutter_app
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

## 12. ESP32 Firmware Setup

1. Install Arduino IDE.
2. Install the ESP32 board package.
3. Install the required sensor, GPS and audio libraries.
4. Add the included Edge Impulse library.
5. Open the Secure360 ESP32 firmware.
6. Select the correct ESP32 board and port.
7. Configure the hardware connections.
8. Compile and upload the firmware.

## 13. Technical Demonstration and Evidence

The following evidence is intended to demonstrate the prototype's implementation and testing.

| Evidence           | Description                                    |
| ------------------ | ---------------------------------------------- |
| Hardware prototype | ESP32 and motion-sensor setup                  |
| AI implementation  | Edge Impulse model and inference               |
| Accident detection | Sensor readings and verification workflow      |
| Mobile application | Flutter application interface                  |
| GPS functionality  | Location acquisition and display               |
| Communication      | Hardware-to-mobile communication               |
| Emergency workflow | Demonstration of configured emergency response |

Screenshots, test results and implementation evidence should be added as they are verified.

## 14. Phase 2 Requirement Mapping

| Requirement                                         | Implementation area                     | Evidence                                  |
| --------------------------------------------------- | --------------------------------------- | ----------------------------------------- |
| R1 – ESP32 accident detection and phone alert chain | ESP32 firmware and Flutter application  | Hardware and alert demonstration          |
| R2 – AI incident classifier                         | Edge Impulse and motion verification    | Model and inference demonstration         |
| R3 – Nearby-helper network and response tracking    | Application and response workflow       | Functional demonstration and screenshots  |
| R4 – Role-based access and location protection      | Application security and access control | Implementation and security test evidence |

The evidence for each requirement should reflect the functionality actually implemented and tested in the submitted prototype.

## 15. Demo Video

Watch the Secure360 project demonstration:

[**Secure360 – Project Demonstration**](https://youtu.be/YH2VKQ16O34)

The video provides a visual reference to the project prototype and its demonstrated functionality.

## 16. Project Objectives

- Develop an integrated personal safety solution.
- Identify potential emergency situations using motion sensors.
- Apply machine learning to motion classification.
- Support location-based emergency information.
- Enable communication between hardware and the mobile application.
- Reduce unnecessary emergency alerts through verification.

## 17. Future Enhancements

- Improved accident-specific AI classification.
- Enhanced nearby-helper response network.
- Emergency response tracking.
- Improved location-sharing mechanisms.
- Additional testing with real-world accident and non-accident motion data.
- Enhanced security and role-based access control.

## 18. Evidence and Verification Links

- **GitHub Repository:** [https://github.com/hiddu07/HWA26-9RYW](https://github.com/hiddu07/HWA26-9RYW)
- **Flutter Source Code:** [https://github.com/hiddu07/HWA26-9RYW/tree/main/flutter_app](https://github.com/hiddu07/HWA26-9RYW/tree/main/flutter_app)
- **ESP32 Firmware:** [https://github.com/hiddu07/HWA26-9RYW/tree/main/esp32_firmware](https://github.com/hiddu07/HWA26-9RYW/tree/main/esp32_firmware)
- **Edge Impulse Project:** [https://studio.edgeimpulse.com/studio/1197389](https://studio.edgeimpulse.com/studio/1197389)
- **Demo Video:** [https://youtu.be/YH2VKQ16O34](https://youtu.be/YH2VKQ16O34)

**AI Model:** Edge Impulse – Secure360, Deployment Version 8.

---

**Secure360 – Making Personal Safety Smarter Through AI and Technology.**
