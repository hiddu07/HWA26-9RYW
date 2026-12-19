SECURE360 — ESP32 + EDGE IMPULSE SOURCE PACKAGE
Hackathon reference: HWA26-9RYW

CONTENTS
- Secure360_ESP32_AI/Secure360_ESP32_AI.ino
  Complete firmware, based on the uploaded original Arduino source.
- libraries/Secure360_EI/
  Edge Impulse generated C++ inference SDK and model files.
- This README

PRESERVED ORIGINAL FEATURES
- BLE device name, service/characteristic UUIDs, newline protocol, multi-client
  application-level connection tracking, HELLO/notification handling.
- Flutter command handling and existing event names.
- Physical SOS/women-safety button and three-short-press response logic.
- DFPlayer Mini queue, retry logic and audio track behaviour.
- GPS emergency capture and existing emergency timing.
- MPU6500 I2C initialization, bus recovery and watchdog/state-machine handling.

CHANGES IN THIS REVISION
1. MPU6500 accelerometer configured to +/-8g (ACCEL_CONFIG = 0x10).
   Conversion is 4096 LSB/g. Gyroscope remains +/-250 degrees/second
   (GYRO_CONFIG = 0x00; 131 LSB per degree/second).
2. 3g impact trigger retained and now uses the matching +/-8g conversion.
3. Edge Impulse captures 150 frames x 3 axes at 100 Hz and classifies Fall/Stand.
4. An AI Stand/low-Fall score no longer cancels the event immediately.
   AI is supporting evidence; the full 30-second recovery verification always
   runs after a 3g impact.
5. Existing recovery rule checks accelerometer, gyroscope and orientation.
   Two or more movement signals must persist for the configured confirmation
   interval to cancel. If no recovery is confirmed by 30 seconds, the existing
   emergency chain is started.
6. Removed the hard-coded demo latitude/longitude. No fresh GPS fix results in
   GPS_STATUS:NO_FIX. Invalid satellite/speed/altitude fields are omitted
   rather than sent as fabricated zero values.

IMPORTANT MODEL INPUT UNIT CHECK
The Edge Impulse export confirms:
- 150 frames, 3 axes, 100 Hz, labels Fall and Stand.
- The export does not state the physical acceleration unit used in the
  original training samples. The firmware currently supplies acceleration in g.
- EI_ACCEL_SCALE_TO_TRAINING_UNITS is set to 1.0. Keep this only if the model
  was trained with acceleration in g. If the original training data was in
  m/s^2, change it to 9.80665. Do not guess: check the original training CSV
  or Edge Impulse data explorer before relying on confidence scores.
- The model is Fall/Stand, not a motorcycle-crash-specific classifier.
  It has not been validated here for motorcycle accidents.

HARDWARE/PIN ASSUMPTIONS PRESERVED FROM YOUR ORIGINAL CODE
- MPU6500 I2C address: 0x68; SDA GPIO21; SCL GPIO22.
- SOS button: GPIO27, INPUT_PULLUP.
- GPS UART2: ESP32 RX GPIO16, TX GPIO17, baud 115200.
- DFPlayer UART1: ESP32 RX GPIO5, TX GPIO18; 1k series resistor on ESP32 TX
  to DFPlayer RX as in the original wiring notes.
- BLE uses the original classic ESP32 BLE API and UUIDs.

BOARD SELECTION
You selected MPU6500, but the exact ESP32 board/module is still unknown.
The GPIO assignments above are inherited from your original firmware and
assume a classic ESP32-compatible board. In Arduino IDE, do not select a board
by guessing. Identify the module/board marking first, then select its exact
ESP32 target. GPIO availability and BLE support vary across ESP32 variants.

INSTALLATION
1. Extract this ZIP.
2. Copy the folder libraries/Secure360_EI into your Arduino sketchbook's
   libraries folder. Default macOS path:
   ~/Documents/Arduino/libraries/Secure360_EI
3. Restart Arduino IDE.
4. Open Secure360_ESP32_AI/Secure360_ESP32_AI.ino.
5. Install/verify these dependencies:
   - ESP32 Arduino board package matching your actual board.
   - TinyGPSPlus
   - DFRobotDFPlayerMini
   BLEDevice/BLEServer and Wire come from the ESP32 Arduino core.
6. Select the actual board and serial port. Compile before uploading.

VALIDATION STATUS
This source has been checked for source-level consistency (one setup(), one
loop(), no hard-coded demo coordinates, matching MPU6500 +/-8g scaling and
the intended state transitions). It has NOT been compiled against your exact
ESP32 board/core or physically tested with your wiring in this environment.
Before real use, test on a bench with controlled sensor movements, verify GPS
baud and the Edge Impulse training units, and check the Flutter app's handling
of GPS_STATUS:NO_FIX and omitted optional GPS fields. Do not rely on this as a
certified crash detector or for emergency protection until validated.

LICENCE
The generated Edge Impulse model metadata states that the generated SDK
requires an active eligible paid Edge Impulse subscription. Keep the
subscription active and comply with the applicable Edge Impulse terms.
Retain all included third-party licence notices.
