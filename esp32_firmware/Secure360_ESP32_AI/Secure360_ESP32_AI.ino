#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <TinyGPS++.h>
#include <HardwareSerial.h>
#include <DFRobotDFPlayerMini.h>
#include <Wire.h>
#include <math.h>
#include <string.h>
#include <esp_task_wdt.h>
#include <esp_idf_version.h>
#include <esp_system.h>
#include <Secure360_EI_inferencing.h>

// =====================================================
// SECURE360 - ESP32 + EDGE IMPULSE FIRMWARE
// Preserves original BLE, GPS, DFPlayer, SOS and state-machine features.
// MPU6500: +/-8g accelerometer, +/-250 dps gyroscope.
// Accident flow: 3g impact -> Edge Impulse Fall/Stand evidence ->
// full 30-second recovery verification -> existing emergency chain.
// =====================================================

// ---------------- PINS ----------------
#define SDA_PIN     21
#define SCL_PIN     22
#define BUTTON_PIN  27
#define MPU_ADDR    0x68

#define GPS_RX      16
#define GPS_TX      17
#define GPS_BAUD    115200


// ---------------- BLUETOOTH / BLE ----------------
// These UUIDs MUST match the Flutter SecureBluetoothService.
#define BLE_DEVICE_NAME       "SECURE360_BLE"
#define BLE_SERVICE_UUID      "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define BLE_TX_UUID           "beb5483e-36e1-4688-b7f5-ea07361b26a8" // ESP32 -> Flutter (NOTIFY)
#define BLE_RX_UUID           "beb5483e-36e1-4688-b7f5-ea07361b26a9" // Flutter -> ESP32 (WRITE)

BLEServer* bleServer = nullptr;
BLECharacteristic* bleTxCharacteristic = nullptr;
BLECharacteristic* bleRxCharacteristic = nullptr;

// Maximum number of phones this firmware is designed to keep connected.
// The ESP32 BLE stack must also have enough controller connections enabled.
#define MAX_BLE_CLIENTS 3

// This is the application-level count maintained by the BLE callbacks.
// It is deliberately a count rather than a single bool so one phone
// disconnecting does not make the remaining phones appear disconnected.
volatile uint32_t connectedClientCount = 0;

// Becomes true after at least one connected Flutter client has enabled
// notifications and completed the HELLO handshake. A disconnect only
// clears this when the LAST connected client is gone.
volatile bool bleNotificationsReady = false;

String btBuffer = "";

// Status of the most recent ESP32 -> Flutter event transfer.
String eventTransferStatus = "READY";

// Forward declaration because the RX callback is defined before
// processBluetoothCommand().
void processBluetoothCommand(String command);

// Send one newline-terminated line from ESP32 -> Flutter.
// Flutter's BLE service collects newline-delimited messages.
bool sendBLELine(const String& line) {
 if (connectedClientCount == 0 ||
     bleTxCharacteristic == nullptr ||
     !bleNotificationsReady) {
   return false;
 }

 String payload = line;
 if (!payload.endsWith("\n")) {
   payload += "\n";
 }

 // Classic ESP32 BLE notifications can be limited to 20 bytes when
 // the negotiated ATT MTU is still 23. Flutter already has a newline
 // reassembly buffer, so split long protocol lines into safe chunks.
 const size_t MAX_NOTIFY_BYTES = 20;

 for (size_t offset = 0; offset < payload.length(); offset += MAX_NOTIFY_BYTES) {
   size_t chunkLength = payload.length() - offset;
   if (chunkLength > MAX_NOTIFY_BYTES) {
     chunkLength = MAX_NOTIFY_BYTES;
   }

   String chunk = payload.substring(offset, offset + chunkLength);
   bleTxCharacteristic->setValue(chunk.c_str());
   bleTxCharacteristic->notify();

   // Give the BLE stack a little time between notifications so a burst
   // of GPS/event packets does not congest the notification queue.
   delay(3);
 }

 return true;
}

class Secure360ServerCallbacks : public BLEServerCallbacks {
 void onConnect(BLEServer* server) override {
   connectedClientCount++;

   Serial.println();
   Serial.println("================================");
   Serial.println("BLE CLIENT CONNECTED");
   Serial.println("================================");
   Serial.print("Connected clients: ");
   Serial.print(connectedClientCount);
   Serial.print("/");
   Serial.println(MAX_BLE_CLIENTS);

   // Do NOT clear bleNotificationsReady here. Another phone may already
   // be connected and subscribed to notifications. The newly connected
   // phone will complete HELLO independently.

   // Keep advertising while there is room for another phone.
   if (connectedClientCount < MAX_BLE_CLIENTS) {
     server->startAdvertising();
     Serial.println("BLE advertising restarted: READY FOR ANOTHER PHONE");
   } else {
     Serial.println("MAX BLE CLIENTS REACHED: ADVERTISING PAUSED");
   }
 }

 void onDisconnect(BLEServer* server) override {
   if (connectedClientCount > 0) {
     connectedClientCount--;
   }

   Serial.println();
   Serial.println("================================");
   Serial.println("BLE CLIENT DISCONNECTED");
   Serial.println("================================");
   Serial.print("Connected clients: ");
   Serial.print(connectedClientCount);
   Serial.print("/");
   Serial.println(MAX_BLE_CLIENTS);

   // Only clear the notification-ready state when NO phones remain.
   if (connectedClientCount == 0) {
     bleNotificationsReady = false;
     btBuffer = "";
     Serial.println("NO BLE CLIENTS REMAINING");
   }

   // Make Secure360 discoverable again whenever there is capacity.
   if (connectedClientCount < MAX_BLE_CLIENTS) {
     server->startAdvertising();
     Serial.println("BLE advertising restarted: READY FOR ANOTHER PHONE");
   }
 }
};

class Secure360RxCallbacks : public BLECharacteristicCallbacks {
 void onWrite(BLECharacteristic* characteristic) override {
   String value = characteristic->getValue();

   if (value.length() == 0) {
     return;
   }

   Serial.print("Flutter -> ESP32 BLE: ");
   Serial.println(value);

   // Flutter sends commands as command + newline. Handle one or
   // multiple newline-delimited commands safely if they arrive together.
   btBuffer += value;

   while (btBuffer.indexOf('\n') >= 0) {
     int newlineIndex = btBuffer.indexOf('\n');
     String command = btBuffer.substring(0, newlineIndex);
     btBuffer.remove(0, newlineIndex + 1);

     command.trim();
     if (command.length() > 0) {
       processBluetoothCommand(command);
     }
   }

   // Also protect against malformed/no-newline input growing forever.
   if (btBuffer.length() > 100) {
     btBuffer = "";
   }
 }
};

void initSecure360BLE() {
 Serial.println("Starting Secure360 BLE...");

 BLEDevice::init(BLE_DEVICE_NAME);

 bleServer = BLEDevice::createServer();
 bleServer->setCallbacks(new Secure360ServerCallbacks());

 BLEService* service = bleServer->createService(BLE_SERVICE_UUID);

 // ESP32 -> Flutter: notifications.
 bleTxCharacteristic = service->createCharacteristic(
   BLE_TX_UUID,
   BLECharacteristic::PROPERTY_NOTIFY
 );
 bleTxCharacteristic->addDescriptor(new BLE2902());

 // Flutter -> ESP32: commands.
 bleRxCharacteristic = service->createCharacteristic(
   BLE_RX_UUID,
   BLECharacteristic::PROPERTY_WRITE |
   BLECharacteristic::PROPERTY_WRITE_NR
 );
 bleRxCharacteristic->setCallbacks(new Secure360RxCallbacks());

 service->start();

 BLEAdvertising* advertising = bleServer->getAdvertising();
 advertising->addServiceUUID(BLE_SERVICE_UUID);
 advertising->setScanResponse(true);
 advertising->setMinPreferred(0x06);
 advertising->setMaxPreferred(0x12);
 advertising->start();

 Serial.println("BLE DEVICE: SECURE360_BLE");
 Serial.print("BLE MAX CLIENTS: ");
 Serial.println(MAX_BLE_CLIENTS);
 Serial.println("BLE SERVICE: 4fafc201-1fb5-459e-8fcc-c5c9c331914b");
 Serial.println("BLE TX: beb5483e-36e1-4688-b7f5-ea07361b26a8");
 Serial.println("BLE RX: beb5483e-36e1-4688-b7f5-ea07361b26a9");
 Serial.println("BLE advertising started");
}

// ---------------- GPS ----------------
TinyGPSPlus gps;
HardwareSerial GPS(2);

// ---------------- DFPLAYER MINI ----------------
// DFPlayer TX -> ESP32 GPIO5 (UART RX)
// DFPlayer RX <- ESP32 GPIO18 (UART TX) through 1k series resistor
// FAT32 SD card: /mp3/0001.mp3 ... /mp3/0005.mp3
// playMp3Folder() selects by filename rather than root copy order.
HardwareSerial dfSerial(1);
DFRobotDFPlayerMini player;
bool dfPlayerReady = false;

const uint8_t AUDIO_QUEUE_SIZE = 8;
uint8_t audioQueue[AUDIO_QUEUE_SIZE];
uint8_t audioHead = 0, audioTail = 0, audioCount = 0;
bool audioPlaying = false;
uint8_t audioCurrentTrack = 0;
unsigned long audioStartedAt = 0;
unsigned long audioLastCommandAt = 0;
unsigned long audioLastInitAttemptAt = 0;
uint8_t audioInitAttempts = 0;
const uint8_t AUDIO_MAX_INIT_ATTEMPTS = 3;
const unsigned long AUDIO_INIT_RETRY_MS = 15000;
const unsigned long AUDIO_COMMAND_GAP_MS = 350;
// Safety fallback only: change this to exceed your LONGEST MP3 duration.
// If completion notifications are missed, queued audio resumes after this.
const unsigned long AUDIO_MAX_TRACK_MS = 15000;

void initializeDFPlayer() {
 Serial.println("DFPLAYER: starting UART at 9600, RX=5 TX=18");
 dfSerial.begin(9600, SERIAL_8N1, 5, 18);
 // Module and SD card need time after power-up before the reset/handshake.
 delay(2500);
 audioLastInitAttemptAt = millis();
 audioInitAttempts = 1;
 Serial.println("DFPLAYER: initialization attempt 1/3");
 dfPlayerReady = player.begin(dfSerial, true, true);
 if (!dfPlayerReady) {
   Serial.println("DFPLAYER: no valid UART/card response; will retry in NORMAL state");
   return;
 }
 player.setTimeOut(500);
 player.volume(20);
 Serial.println("DFPLAYER: READY (UART/card handshake received)");
}

// Queue playback requests. No player commands from BLE callbacks or MPU
// state transitions: only updateDFPlayerAudio() touches the module at runtime.
void playAudioTrack(uint8_t trackNumber) {
 if (trackNumber < 1 || trackNumber > 5) return;
 if (audioCount >= AUDIO_QUEUE_SIZE) {
   Serial.println("DFPLAYER: queue full; track dropped");
   return;
 }
 audioQueue[audioTail] = trackNumber;
 audioTail = (audioTail + 1) % AUDIO_QUEUE_SIZE;
 audioCount++;
 Serial.print("DFPLAYER: queued track ");
 Serial.println(trackNumber);
}

bool isAudioRetrySafe(); // defined after State and state

void updateDFPlayerAudio() {
 unsigned long now = millis();
 if (!dfPlayerReady) {
   // Retry only while idle/normal: begin() can block waiting for UART.
   if (isAudioRetrySafe() && audioInitAttempts < AUDIO_MAX_INIT_ATTEMPTS &&
       now - audioLastInitAttemptAt >= AUDIO_INIT_RETRY_MS) {
     audioLastInitAttemptAt = now;
     audioInitAttempts++;
     Serial.print("DFPLAYER: initialization attempt ");
     Serial.print(audioInitAttempts);
     Serial.println("/3");
     dfPlayerReady = player.begin(dfSerial, true, true);
     if (dfPlayerReady) {
       player.setTimeOut(500);
       player.volume(20);
       Serial.println("DFPLAYER: recovered and READY");
     } else {
       Serial.println("DFPLAYER: retry failed; check SD/power/TX/RX");
     }
   }
   return;
 }

 // Consume library events, including end-of-playback and SD failures.
 if (player.available()) {
   uint8_t type = player.readType();
   int value = player.read();
   if (type == DFPlayerPlayFinished) {
     Serial.print("DFPLAYER: playback finished, reported index ");
     Serial.println(value);
     audioPlaying = false;
     audioLastCommandAt = millis();
   } else if (type == DFPlayerCardRemoved) {
     Serial.println("DFPLAYER ERROR: SD card removed");
     audioPlaying = false;
     dfPlayerReady = false;
     audioInitAttempts = 0;
     audioLastInitAttemptAt = millis();
   } else if (type == DFPlayerCardOnline) {
     Serial.println("DFPLAYER: SD card online");
   } else if (type == DFPlayerError) {
     Serial.print("DFPLAYER ERROR CODE: ");
     Serial.println(value);
     if (value == Busy || value == FileMismatch || value == FileIndexOut) {
       audioPlaying = false;
       audioLastCommandAt = millis();
     }
   } else if (type == TimeOut || type == WrongStack) {
     Serial.print("DFPLAYER UART EVENT: ");
     Serial.println(type);
   }
 }

 now = millis();
 if (audioPlaying && now - audioStartedAt >= AUDIO_MAX_TRACK_MS) {
   Serial.println("DFPLAYER: playback completion timeout; advancing queue");
   audioPlaying = false;
   audioLastCommandAt = now;
 }
 if (audioPlaying || audioCount == 0 ||
     now - audioLastCommandAt < AUDIO_COMMAND_GAP_MS) return;

 audioCurrentTrack = audioQueue[audioHead];
 audioHead = (audioHead + 1) % AUDIO_QUEUE_SIZE;
 audioCount--;
 Serial.print("DFPLAYER: playing /mp3/000");
 Serial.print(audioCurrentTrack);
 Serial.println(".mp3");
 player.playMp3Folder(audioCurrentTrack);
 audioPlaying = true;
 audioStartedAt = millis();
 audioLastCommandAt = audioStartedAt;
}
unsigned long lastGPSCharacterTime = 0;

// GPS is NOT parsed/transmitted continuously. It is activated only
// after a real emergency trigger.
bool emergencyGPSCaptureActive = false;
bool gpsUartActive = true;
unsigned long emergencyGPSCaptureStart = 0;
const unsigned long GPS_CAPTURE_TIMEOUT = 2000;
const uint16_t GPS_CHARS_PER_LOOP = 128;

bool emergencyGPSReady = false;

// ---------------- MPU6500 REGISTERS ----------------
#define PWR_MGMT_1  0x6B
#define ACCEL_CONFIG 0x1C
#define GYRO_CONFIG  0x1B
#define ACCEL_XOUT_H 0x3B
#define WHO_AM_I     0x75

// ---------------- ACCIDENT LOGIC ----------------
const float IMPACT_THRESHOLD_G = 3.0;

const unsigned long SETTLE_TIME = 1000;
const unsigned long VERIFY_TIME = 30000;

const float ACCEL_MOVEMENT_THRESHOLD = 0.25;
const float GYRO_MOVEMENT_THRESHOLD = 35.0;
const float ORIENTATION_CHANGE_THRESHOLD = 15.0;

const unsigned long MOVEMENT_CONFIRM_TIME = 500;

const int REQUIRED_MOVEMENT_SAMPLES = 3;
const int BASELINE_SAMPLES = 20;

// Edge Impulse model: 150 frames x 3 accelerometer axes at 100 Hz.
// MPU6500 is configured to +/-8g: 4096 LSB/g.
// IMPORTANT: set this multiplier to match the original model training units.
// 1.0 = training data in g; 9.80665 = training data in m/s^2.
const float EI_ACCEL_SCALE_TO_TRAINING_UNITS = 1.0f;
const float EI_FALL_CONFIDENCE_THRESHOLD = 0.60f;
float eiFallConfidence = 0.0f;
bool eiInferenceSucceeded = false;
bool eiFallAccepted = false;

// ---------------- EMERGENCY ----------------
// Accident emergency window
const unsigned long EMERGENCY_TIME = 2UL * 60UL * 1000UL;

// Women's safety indication window
const unsigned long WOMEN_SAFETY_TIME = 60UL * 1000UL;

const unsigned long THREE_PRESS_TIMEOUT = 10000;

const unsigned long BUTTON_DEBOUNCE = 50;
const unsigned long SHORT_MIN = 200;
const unsigned long SHORT_MAX = 1500;


// Limit MPU reads to 100 Hz instead of hammering the shared I2C bus.
const unsigned long MPU_READ_INTERVAL = 10;
unsigned long lastMPURead = 0;

// If the main loop genuinely stops running, reset automatically.
const uint32_t SECURE360_WDT_TIMEOUT_MS = 8000;

// ---------------- MPU6500 STATUS ----------------
bool mpuConnected = false;

uint8_t mpuReadFailures = 0;
const uint8_t MPU_I2C_RETRIES = 2;
const uint16_t I2C_TIMEOUT_MS = 20;

// During an impact/verification sequence, an I2C failure must never
// reboot the ESP32 or silently move the state to NORMAL.  At most two
// bus-recovery attempts are allowed for one accident-verification run.
// This keeps recovery bounded and prevents an I2C fault from creating
// a retry/lag loop during a presentation.
const uint8_t MAX_IMPACT_I2C_RECOVERY_ATTEMPTS = 2;
const unsigned long IMPACT_I2C_RECOVERY_COOLDOWN_MS = 500;
// Never let a sensor fault leave the accident state stuck forever.
// After the impact was already detected, an unrecoverable MPU fault is
// handled conservatively as an accident rather than returning to NORMAL.
const unsigned long IMPACT_I2C_FAULT_MAX_WAIT_MS = 4000;
uint8_t impactI2CRecoveryAttempts = 0;
bool impactI2CFaultPaused = false;
unsigned long impactI2CFaultSince = 0;
unsigned long nextImpactI2CRecoveryAttempt = 0;

bool i2cWatchdogArmed = false;

// ---------------- STATES ----------------
enum State {
 NORMAL,
 SETTLING,
 VERIFYING,
 EMERGENCY_ACTIVE,
 WOMEN_SAFETY_EMERGENCY,
 ACCIDENT_CANCELLED,
 NOT_BADLY_INJURED,
 NO_RESPONSE
};

State state = NORMAL;

bool isAudioRetrySafe() { return state == NORMAL; }


// ---------------- BUTTON ----------------
bool rawButtonState = HIGH;
bool stableButtonState = HIGH;
bool buttonPressed = false;

// State in which the button press started.
// This prevents a press that started during accident verification
// from becoming a 3-press accident response if the state changes
// before the button is released.
State buttonStateAtPress = NORMAL;

unsigned long lastRawChange = 0;
unsigned long buttonPressStart = 0;

int pressCount = 0;
unsigned long firstPressTime = 0;

// ---------------- TIMERS ----------------
unsigned long impactTime = 0;
unsigned long verificationStart = 0;
unsigned long emergencyStart = 0;
unsigned long womenSafetyStart = 0;
unsigned long movementStart = 0;
unsigned long temporaryStateStart = 0;

// ---------------- BASELINE ----------------
float baselineX = 0;
float baselineY = 0;
float baselineZ = 0;

bool baselineReady = false;

float baselineSumX = 0;
float baselineSumY = 0;
float baselineSumZ = 0;

int baselineSampleCount = 0;

// ---------------- MOVEMENT ----------------
bool movementCandidate = false;
int movementScore = 0;
int consecutiveMovementSamples = 0;


// =====================================================
// MPU REGISTER FUNCTIONS
// =====================================================

bool writeMPURegister(byte reg, byte value) {
 Wire.beginTransmission(MPU_ADDR);
 Wire.write(reg);
 Wire.write(value);

 uint8_t result = Wire.endTransmission(true);

 if (result != 0) {
   Serial.print("MPU6500 I2C WRITE ERROR: ");
   Serial.println(result);
   return false;
 }

 return true;
}

byte readMPURegister(byte reg) {
 // Use a STOP between register-address write and data read.
 // This deliberately avoids the repeated-start path that was
 // producing intermittent NACKs in the full Secure360 firmware.
 Wire.beginTransmission(MPU_ADDR);
 Wire.write(reg);

 uint8_t writeResult = Wire.endTransmission(true);
 if (writeResult != 0) {
   return 0xFF;
 }

 uint8_t received =
   Wire.requestFrom(MPU_ADDR, (uint8_t)1, true);

 if (received == 1 && Wire.available()) {
   return Wire.read();
 }

 return 0xFF;
}

// =====================================================
// RESET REASON
// =====================================================

void printResetReason() {
 esp_reset_reason_t reason = esp_reset_reason();

 Serial.print("RESET REASON: ");

 switch (reason) {
   case ESP_RST_POWERON: Serial.println("POWER ON"); break;
   case ESP_RST_EXT: Serial.println("EXTERNAL RESET / EN"); break;
   case ESP_RST_SW: Serial.println("SOFTWARE RESET"); break;
   case ESP_RST_PANIC: Serial.println("PANIC"); break;
   case ESP_RST_INT_WDT: Serial.println("INTERRUPT WATCHDOG"); break;
   case ESP_RST_TASK_WDT: Serial.println("TASK WATCHDOG"); break;
   case ESP_RST_WDT: Serial.println("WATCHDOG"); break;
   case ESP_RST_BROWNOUT: Serial.println("BROWNOUT"); break;
   case ESP_RST_DEEPSLEEP: Serial.println("DEEP SLEEP"); break;
   default: Serial.println("OTHER / UNKNOWN"); break;
 }
}

// =====================================================
// WATCHDOG
// =====================================================

void armI2CWatchdog() {
 if (i2cWatchdogArmed) {
   return;
 }

#if ESP_IDF_VERSION_MAJOR >= 5
 esp_task_wdt_config_t config = {
   .timeout_ms = SECURE360_WDT_TIMEOUT_MS,
   .idle_core_mask = (1 << portNUM_PROCESSORS) - 1,
   .trigger_panic = true
 };

 // Initialize the task watchdog only when I2C recovery has failed.
 // This keeps the watchdog out of the normal Secure360 runtime path.
 esp_err_t status = esp_task_wdt_status(NULL);

 if (status == ESP_ERR_INVALID_STATE) {
   esp_task_wdt_init(&config);
 }
 else {
   esp_task_wdt_reconfigure(&config);
 }
#else
 esp_task_wdt_init(SECURE360_WDT_TIMEOUT_MS / 1000, true);
#endif

 esp_task_wdt_add(NULL);
 i2cWatchdogArmed = true;

 Serial.println();
 Serial.println("================================");
 Serial.println("I2C RECOVERY FAILED");
 Serial.println("I2C WATCHDOG ARMED");
 Serial.println("ESP32 WILL RESET IF I2C REMAINS UNRECOVERABLE");
 Serial.println("================================");

 // INTENTIONALLY DO NOT FEED THE WATCHDOG AFTER THIS POINT.
 // If the I2C fault is genuinely unrecoverable, the task watchdog
 // will reset the ESP32 after the configured timeout.
}

// -----------------------------------------------------
// I2C BUS RECOVERY
// -----------------------------------------------------
// If the MPU6500 ever leaves SDA/SCL in a bad state,
// a normal Wire transaction can appear to freeze the
// whole application. Clock the bus manually, then
// recreate the ESP32 I2C peripheral.
void recoverI2CBus() {
 Serial.println("I2C BUS RECOVERY START");

 // Release SDA and manually clock SCL.
 pinMode(SDA_PIN, INPUT_PULLUP);
 pinMode(SCL_PIN, OUTPUT_OPEN_DRAIN);

 digitalWrite(SCL_PIN, HIGH);
 delayMicroseconds(5);

 for (int i = 0; i < 9; i++) {
   digitalWrite(SCL_PIN, LOW);
   delayMicroseconds(5);
   digitalWrite(SCL_PIN, HIGH);
   delayMicroseconds(5);
 }

 // STOP condition.
 pinMode(SDA_PIN, OUTPUT_OPEN_DRAIN);
 digitalWrite(SDA_PIN, LOW);
 delayMicroseconds(5);
 digitalWrite(SCL_PIN, HIGH);
 delayMicroseconds(5);
 digitalWrite(SDA_PIN, HIGH);
 delayMicroseconds(5);

 // Recreate the I2C peripheral.
 Wire.end();
 Wire.begin(SDA_PIN, SCL_PIN);
 Wire.setClock(100000);
 Wire.setTimeOut(I2C_TIMEOUT_MS);

 delay(2);

 Serial.println("I2C BUS RECOVERY COMPLETE");
}

// -----------------------------------------------------
// MPU INITIALIZATION / REINITIALIZATION
// -----------------------------------------------------
bool readMPU(
 int16_t &ax, int16_t &ay, int16_t &az,
 int16_t &gx, int16_t &gy, int16_t &gz
);

bool initializeMPU() {
 Serial.println("Initializing MPU6500...");

 // Check that the slave acknowledges its address.
 Wire.beginTransmission(MPU_ADDR);
 uint8_t addressResult = Wire.endTransmission(true);

 if (addressResult != 0) {
   Serial.print("MPU6500 ADDRESS CHECK FAILED: ");
   Serial.println(addressResult);
   return false;
 }

 byte who = readMPURegister(WHO_AM_I);

 Serial.print("WHO_AM_I: 0x");
 if (who < 0x10) Serial.print('0');
 Serial.println(who, HEX);

 // MPU-6500 WHO_AM_I reset value is 0x70.
 if (who != 0x70) {
   Serial.println("ERROR: EXPECTED MPU6500 WHO_AM_I = 0x70");
   return false;
 }

 // Wake MPU6500.
 if (!writeMPURegister(PWR_MGMT_1, 0x00)) {
   Serial.println("MPU6500 WAKE WRITE FAILED");
   return false;
 }
 delay(5);

 // Accelerometer +/-8g (AFS_SEL=2, register value 0x10).
 // This range is required for a meaningful 3g impact threshold.
 if (!writeMPURegister(ACCEL_CONFIG, 0x10)) {
   Serial.println("MPU6500 ACCEL CONFIG FAILED");
   return false;
 }

 // Gyroscope �250�/s.
 if (!writeMPURegister(GYRO_CONFIG, 0x00)) {
   Serial.println("MPU6500 GYRO CONFIG FAILED");
   return false;
 }

 delay(5);

 // One real data read verifies that the sensor is usable,
 // not merely that its address acknowledged.
 int16_t ax, ay, az, gx, gy, gz;
 if (!readMPU(ax, ay, az, gx, gy, gz)) {
   Serial.println("MPU6500 DATA VERIFICATION FAILED");
   return false;
 }

 Serial.println("MPU6500 READY (+/-8g accel, +/-250 dps gyro)");
 return true;
}
bool readMPUOnce(
 int16_t &ax,
 int16_t &ay,
 int16_t &az,
 int16_t &gx,
 int16_t &gy,
 int16_t &gz
) {
 // Use a STOP between the register-address write and the 14-byte read.
 // This is the transaction sequence that was stable in the standalone
 // MPU6500 diagnostic and avoids the repeated-start path.
 Wire.beginTransmission(MPU_ADDR);
 Wire.write(ACCEL_XOUT_H);

 uint8_t writeResult = Wire.endTransmission(true);
 if (writeResult != 0) {
   return false;
 }

 uint8_t received =
   Wire.requestFrom(MPU_ADDR, (uint8_t)14, true);

 if (received != 14 || Wire.available() < 14) {
   while (Wire.available()) {
     Wire.read();
   }
   return false;
 }

 uint8_t data[14];
 for (uint8_t i = 0; i < 14; i++) {
   data[i] = Wire.read();
 }

 ax = (int16_t)(((uint16_t)data[0] << 8) | data[1]);
 ay = (int16_t)(((uint16_t)data[2] << 8) | data[3]);
 az = (int16_t)(((uint16_t)data[4] << 8) | data[5]);

 // data[6..7] = temperature.

 gx = (int16_t)(((uint16_t)data[8] << 8) | data[9]);
 gy = (int16_t)(((uint16_t)data[10] << 8) | data[11]);
 gz = (int16_t)(((uint16_t)data[12] << 8) | data[13]);

 return true;
}

// ONE retry layer only:
// first read + exactly TWO quick retries maximum.
// The state machine must call this function only once per sample.
bool readMPU(
 int16_t &ax,
 int16_t &ay,
 int16_t &az,
 int16_t &gx,
 int16_t &gy,
 int16_t &gz
) {
 for (uint8_t attempt = 0; attempt <= MPU_I2C_RETRIES; attempt++) {
   if (readMPUOnce(ax, ay, az, gx, gy, gz)) {
     return true;
   }

   if (attempt < MPU_I2C_RETRIES) {
     Serial.print("MPU6500 I2C READ FAILED - RETRY #");
     Serial.println(attempt + 1);
     delay(2);
   }
 }

 Serial.println("MPU6500 I2C READ FAILED - 2 RETRIES EXHAUSTED");
 return false;
}


// =====================================================
// ORIENTATION CHANGE
// =====================================================

float calculateOrientationChange(
 float x,
 float y,
 float z
) {
 float magnitude = sqrt(x*x + y*y + z*z);

 if (magnitude < 0.01) {
   return 0;
 }

 float nx = x / magnitude;
 float ny = y / magnitude;
 float nz = z / magnitude;

 float baselineMagnitude =
   sqrt(
     baselineX * baselineX +
     baselineY * baselineY +
     baselineZ * baselineZ
   );

 if (baselineMagnitude < 0.01) {
   return 0;
 }

 float bx = baselineX / baselineMagnitude;
 float by = baselineY / baselineMagnitude;
 float bz = baselineZ / baselineMagnitude;

 float dot = nx * bx + ny * by + nz * bz;

 dot = constrain(dot, -1.0, 1.0);

 return acos(dot) * 180.0 / PI;
}

// =====================================================
// BUTTON RESET
// =====================================================

void resetButtonSystem() {
 pressCount = 0;
 firstPressTime = 0;

 buttonPressed = false;
 buttonPressStart = 0;
 buttonStateAtPress = NORMAL;

 rawButtonState = digitalRead(BUTTON_PIN);
 stableButtonState = rawButtonState;

 lastRawChange = millis();
}

// =====================================================
// IMPACT I2C FAULT PAUSE / RESUME
// =====================================================
//
// If the MPU read fails during SETTLING or VERIFYING, the accident
// decision clock is paused.  This prevents a sensor outage from
// consuming the 1-second settling or 10-second verification window.
// When the MPU is recovered, only the actual sensor-outage duration
// is removed from the timer.

void pauseImpactVerificationForI2CFault() {
 if (state != SETTLING && state != VERIFYING) {
   return;
 }

 if (!impactI2CFaultPaused) {
   impactI2CFaultPaused = true;
   impactI2CFaultSince = millis();
   Serial.println("IMPACT VERIFICATION PAUSED: I2C/MPU FAULT");
 }
}

void resumeImpactVerificationAfterI2CRecovery() {
 if (!impactI2CFaultPaused) {
   return;
 }

 unsigned long pausedFor = millis() - impactI2CFaultSince;

 if (state == SETTLING) {
   impactTime += pausedFor;
 }
 else if (state == VERIFYING) {
   verificationStart += pausedFor;
 }

 impactI2CFaultPaused = false;
 impactI2CFaultSince = 0;

 Serial.print("IMPACT VERIFICATION RESUMED AFTER I2C PAUSE: ");
 Serial.print(pausedFor);
 Serial.println(" ms");
}


// =====================================================
// COMPLETE STATE RESET (USED BY LEGACY/EXPLICIT RESET PATHS)
// =====================================================

void resetSystem() {
 state = NORMAL;

 baselineReady = false;
 baselineSampleCount = 0;

 baselineSumX = 0;
 baselineSumY = 0;
 baselineSumZ = 0;

 baselineX = 0;
 baselineY = 0;
 baselineZ = 0;

 movementCandidate = false;
 movementScore = 0;
 consecutiveMovementSamples = 0;
 movementStart = 0;

 impactTime = 0;
 verificationStart = 0;
 eiFallConfidence = 0.0f;
 eiInferenceSucceeded = false;
 eiFallAccepted = false;
 emergencyStart = 0;
 womenSafetyStart = 0;
 temporaryStateStart = 0;
 mpuReadFailures = 0;

 impactI2CRecoveryAttempts = 0;
 impactI2CFaultPaused = false;
 impactI2CFaultSince = 0;
 nextImpactI2CRecoveryAttempt = 0;

 emergencyGPSCaptureActive = false;
 emergencyGPSReady = false;
 lastGPSCharacterTime = 0;
 stopGPSUART();

 resetButtonSystem();
 eventTransferStatus = "READY";

 // Notify Flutter when the state returns to NORMAL.
 if (connectedClientCount > 0) {
   if (sendBLELine("SECURE360_EVENT|NORMAL")) {
     Serial.println("BT EVENT SENT: NORMAL");
   }
 }

 Serial.println();
 Serial.println("================================");
 Serial.println("SYSTEM -> NORMAL");
 Serial.println("READY FOR NEXT ACCIDENT");
 Serial.println("================================");

}

// =====================================================
// EDGE IMPULSE FALL CLASSIFIER
// =====================================================
// Captures exactly 150 accelerometer frames at 100 Hz (10 ms interval),
// in X,Y,Z order, matching this model's metadata. This is a Fall/Stand
// classifier, not a motorcycle-crash-specific model.
bool runSecure360EdgeImpulse(float &fallConfidence) {
  static float eiInput[EI_CLASSIFIER_DSP_INPUT_FRAME_SIZE];
  int16_t ax, ay, az, gx, gy, gz;
  const uint32_t sampleIntervalUs = EI_CLASSIFIER_INTERVAL_MS * 1000UL;
  uint32_t nextSampleUs = micros();

  Serial.println("EDGE IMPULSE: CAPTURING 150 ACCELEROMETER FRAMES");
  for (size_t i = 0; i < EI_CLASSIFIER_RAW_SAMPLE_COUNT; ++i) {
    while ((int32_t)(micros() - nextSampleUs) < 0) {
      delayMicroseconds(100);
    }
    if (!readMPU(ax, ay, az, gx, gy, gz)) {
      Serial.println("EDGE IMPULSE: MPU READ FAILED; CLASSIFICATION UNAVAILABLE");
      return false;
    }
    eiInput[i * 3 + 0] = (float)ax / 4096.0f * EI_ACCEL_SCALE_TO_TRAINING_UNITS;
    eiInput[i * 3 + 1] = (float)ay / 4096.0f * EI_ACCEL_SCALE_TO_TRAINING_UNITS;
    eiInput[i * 3 + 2] = (float)az / 4096.0f * EI_ACCEL_SCALE_TO_TRAINING_UNITS;
    nextSampleUs += sampleIntervalUs;
  }

  signal_t signal;
  if (numpy::signal_from_buffer(eiInput, EI_CLASSIFIER_DSP_INPUT_FRAME_SIZE, &signal) != 0) {
    Serial.println("EDGE IMPULSE: COULD NOT CREATE INPUT SIGNAL");
    return false;
  }

  ei_impulse_result_t result = { 0 };
  EI_IMPULSE_ERROR err = run_classifier(&signal, &result, false);
  if (err != EI_IMPULSE_OK) {
    Serial.print("EDGE IMPULSE: INFERENCE ERROR ");
    Serial.println((int)err);
    return false;
  }

  fallConfidence = 0.0f;
  float standConfidence = 0.0f;
  for (size_t i = 0; i < EI_CLASSIFIER_LABEL_COUNT; ++i) {
    const char *label = result.classification[i].label;
    if (strcmp(label, "Fall") == 0) fallConfidence = result.classification[i].value;
    if (strcmp(label, "Stand") == 0) standConfidence = result.classification[i].value;
  }

  Serial.print("EDGE IMPULSE Fall confidence: ");
  Serial.println(fallConfidence, 4);
  Serial.print("EDGE IMPULSE Stand confidence: ");
  Serial.println(standConfidence, 4);
  return true;
}

// =====================================================
// START IMPACT VERIFICATION
// =====================================================

void startImpactVerification() {
 playAudioTrack(5);
 state = SETTLING;

 impactTime = millis();

 verificationStart = 0;
 eiFallConfidence = 0.0f;
 eiInferenceSucceeded = false;
 eiFallAccepted = false;

 baselineReady = false;
 baselineSampleCount = 0;

 baselineSumX = 0;
 baselineSumY = 0;
 baselineSumZ = 0;

 movementCandidate = false;
 movementScore = 0;
 consecutiveMovementSamples = 0;
 movementStart = 0;

 impactI2CRecoveryAttempts = 0;
 impactI2CFaultPaused = false;
 impactI2CFaultSince = 0;
 nextImpactI2CRecoveryAttempt = 0;

 Serial.println();
 Serial.println("================================");
 Serial.println("IMPACT DETECTED");
 Serial.println("1 SEC SETTLING");
 Serial.println("THEN 30 SEC VERIFICATION");
 Serial.println("================================");

}

// =====================================================
// EMERGENCY BLUETOOTH MESSAGE
// =====================================================
//
// Protocol sent to Flutter:
//
// SECURE360_EVENT|EVENT_NAME
//
// Emergency events are ONE LINE only. GPS is sent separately
// by sendGPS() using the normal GPS protocol. This keeps the
// Bluetooth stream small and easy for Flutter to parse.

bool sendEmergencyBluetoothEvent(const char* eventName) {
 // Emergency events are deliberately ONE LINE only.
 // GPS is sent separately by sendGPS().
 // This avoids sending a large burst of mixed event/GPS data.

 if (connectedClientCount == 0 || !bleNotificationsReady) {
   eventTransferStatus = "NOT SENT";

   Serial.println("BT EVENT: NO FLUTTER CLIENT");
   return false;
 }

 eventTransferStatus = "TRANSFERRING";

 Serial.print("BT EVENT TRANSFERRING: ");
 Serial.println(eventName);

 // Exactly one complete line.
 if (!sendBLELine(String("SECURE360_EVENT|") + eventName)) {
   eventTransferStatus = "NOT SENT";
   return false;
 }

 // The event has been written to the Bluetooth serial stream.
 // This is NOT yet an application-level Flutter ACK.
 eventTransferStatus = "MESSAGE SENT";

 Serial.print("BT EVENT SENT: ");
 Serial.println(eventName);

 return true;
}

// =====================================================
// EVENT-TRIGGERED GPS CAPTURE
// =====================================================
//
// NORMAL:
//   - GPS UART is not parsed.
//   - No GPS is sent to Flutter.
//
// EMERGENCY:
//   - Start parsing GPS only after the emergency trigger.
//   - Wait for a fresh valid location/speed snapshot.
//   - Send the emergency event and ONE GPS snapshot.
//   - Stop GPS parsing again.
//
// The GPS module may continue producing NMEA bytes internally, but the
// ESP32 does not spend CPU time parsing them until an emergency needs them.

void startGPSUART() {
 if (gpsUartActive) {
   return;
 }

 GPS.begin(
   GPS_BAUD,
   SERIAL_8N1,
   GPS_RX,
   GPS_TX
 );

 gpsUartActive = true;
 Serial.println("GPS UART: STARTED");
}

void stopGPSUART() {
 if (!gpsUartActive) {
   return;
 }

 GPS.end();
 gpsUartActive = false;
 Serial.println("GPS UART: STOPPED");
}

void beginEmergencyGPSCapture() {
 startGPSUART();

 emergencyGPSCaptureActive = true;
 emergencyGPSCaptureStart = millis();
 emergencyGPSReady = false;
 lastGPSCharacterTime = 0;

 eventTransferStatus = "GETTING GPS";

 Serial.println("GPS CAPTURE: STARTED");
 Serial.println("GPS CAPTURE: WAITING FOR LOCATION + SPEED");
}

bool hasFreshEmergencyGPS() {
 if (!gps.location.isValid()) {
   return false;
 }

 // Require a recently received GPS fix, not an old cached fix.
 if (gps.location.age() > 3000) {
   return false;
 }

 return true;
}

void sendEmergencyGPSSnapshot() {
 if (connectedClientCount == 0 || !bleNotificationsReady) {
   Serial.println("GPS SNAPSHOT: NO FLUTTER CLIENT");
   return;
 }

 Serial.println("GPS SNAPSHOT: SENDING");

 sendBLELine("GPS_STATUS:CONNECTED");
 if (gps.satellites.isValid()) {
   sendBLELine(String("SAT:") + String(gps.satellites.value()));
 }
 sendBLELine(String("LAT:") + String(gps.location.lat(), 6));
 sendBLELine(String("LON:") + String(gps.location.lng(), 6));
 if (gps.speed.isValid()) {
   sendBLELine(String("SPEED:") + String(gps.speed.kmph(), 2));
 }
 if (gps.altitude.isValid()) {
   sendBLELine(String("ALT:") + String(gps.altitude.meters(), 2));
 }
 sendBLELine("END_GPS");

 Serial.println("GPS SNAPSHOT: SENT");
}

void updateEmergencyGPSCapture() {
 if (!emergencyGPSCaptureActive || !gpsUartActive) {
   return;
 }

 // Parse only a bounded amount of GPS UART data per loop so the GPS
 // capture can never starve MPU6500/button/Bluetooth processing.
 uint16_t processed = 0;

 while (
   GPS.available() &&
   processed < GPS_CHARS_PER_LOOP
 ) {
   char c = GPS.read();
   gps.encode(c);
   lastGPSCharacterTime = millis();
   processed++;
 }

 bool freshFix = hasFreshEmergencyGPS();

 if (freshFix) {
   emergencyGPSReady = true;

   sendEmergencyGPSSnapshot();

   emergencyGPSCaptureActive = false;
   stopGPSUART();
   eventTransferStatus = "MESSAGE SENT";


   Serial.println("GPS CAPTURE: COMPLETE");
   Serial.println("GPS STATUS: FIXED");

   return;
 }

 if (
   millis() - emergencyGPSCaptureStart >=
   GPS_CAPTURE_TIMEOUT
 ) {
   // No demo coordinates or fabricated telemetry are permitted.
   // Report explicitly that the GPS receiver did not obtain a fresh fix.
   emergencyGPSReady = false;

   if (connectedClientCount > 0 && bleNotificationsReady) {
     Serial.println("GPS CAPTURE: TIMEOUT - NO FRESH GPS FIX");
     sendBLELine("GPS_STATUS:NO_FIX");
     sendBLELine("END_GPS");
   }

   emergencyGPSCaptureActive = false;
   stopGPSUART();
   eventTransferStatus = "GPS NO FIX";
   Serial.println("GPS STATUS: NO FIX - NO LOCATION SENT");
 }
}

// =====================================================
// START WOMEN SAFETY EMERGENCY
// =====================================================

void startWomenSafetyEmergency() {
 playAudioTrack(1);
 // Completely separate from the accident 2-minute / 3-press logic.
 state = WOMEN_SAFETY_EMERGENCY;
 womenSafetyStart = millis();

 eventTransferStatus = "TRANSFERRING";
 emergencyGPSReady = false;

 Serial.println();
 Serial.println("================================");
 Serial.println("WOMEN SAFETY EMERGENCY");
 Serial.println("GPS CAPTURE STARTING");
 Serial.println("================================");

 // Send the emergency event immediately for safety.
 bool sent =
   sendEmergencyBluetoothEvent(
     "WOMEN_SAFETY_EMERGENCY"
   );

 if (sent) {
   Serial.println("WOMEN SAFETY EVENT: SENT");
   playAudioTrack(3);
 } else {
   Serial.println("WOMEN SAFETY EVENT: NOT SENT");
 }

 // GPS is fetched only because the emergency was triggered.
 beginEmergencyGPSCapture();
}

// =====================================================
// START ACCIDENT EMERGENCY
// =====================================================

void startEmergency() {
 state = EMERGENCY_ACTIVE;

 emergencyStart = millis();
 eventTransferStatus = "TRANSFERRING";
 emergencyGPSReady = false;

 // Reset the 3-press sequence only when entering accident emergency.
 pressCount = 0;
 firstPressTime = 0;

 Serial.println();
 Serial.println("================================");
 Serial.println("ACCIDENT CONFIRMED");
 Serial.println("EMERGENCY ACTIVE");
 Serial.println("3 SHORT PRESSES = NOT BADLY INJURED");
 Serial.println("2 MINUTE WINDOW");
 Serial.println("GPS CAPTURE STARTING");
 Serial.println("================================");

 // Send emergency event immediately.
 bool sent =
   sendEmergencyBluetoothEvent(
     "ACCIDENT_EMERGENCY"
   );

 if (sent) {
   Serial.println("ACCIDENT EVENT: SENT");
   playAudioTrack(3);
 } else {
   Serial.println("ACCIDENT EVENT: NOT SENT");
 }

 // GPS is fetched only because the accident was confirmed.
 beginEmergencyGPSCapture();
}

// =====================================================
// PROCESS 3 SHORT PRESSES
// =====================================================

void processShortPress() {
 if (state != EMERGENCY_ACTIVE) {
   return;
 }

 unsigned long now = millis();

 if (pressCount == 0) {
   pressCount = 1;
   firstPressTime = now;

   Serial.println("PRESS 1/3 ACCEPTED");
   return;
 }

 if (now - firstPressTime > THREE_PRESS_TIMEOUT) {
   Serial.println("3-PRESS TIMEOUT");
   Serial.println("STARTING NEW SEQUENCE");

   pressCount = 1;
   firstPressTime = now;

   Serial.println("PRESS 1/3 ACCEPTED");
   return;
 }

 if (pressCount == 1) {
   pressCount = 2;

   Serial.println("PRESS 2/3 ACCEPTED");
   return;
 }

 if (pressCount == 2) {
   pressCount = 3;

   Serial.println();
   Serial.println("================================");
   Serial.println("PRESS 3/3 ACCEPTED");
   Serial.println("NOT BADLY INJURED");
   Serial.println("RETURNING TO NORMAL");
   Serial.println("================================");

   state = NOT_BADLY_INJURED;
   temporaryStateStart = millis();

   eventTransferStatus = "TRANSFERRING";

   bool sent =
     sendEmergencyBluetoothEvent(
       "ACCIDENT_NOT_BADLY_INJURED"
     );

   if (sent) {
     Serial.println("NOT-BADLY-INJURED EVENT: SENT");
   } else {
     Serial.println("NOT-BADLY-INJURED EVENT: NOT SENT");
   }

 }
}

// =====================================================
// BUTTON UPDATE
// =====================================================

void updateButton() {
 bool currentRaw = digitalRead(BUTTON_PIN);

 // Detect raw transition.
 if (currentRaw != rawButtonState) {
   rawButtonState = currentRaw;
   lastRawChange = millis();
 }

 // Wait for debounce to settle.
 if (millis() - lastRawChange < BUTTON_DEBOUNCE) {
   return;
 }

 if (currentRaw == stableButtonState) {
   return;
 }

 stableButtonState = currentRaw;

 // ---------------------------------------------------
 // BUTTON PRESSED
 // ---------------------------------------------------
 if (
   stableButtonState == LOW &&
   !buttonPressed
 ) {
   buttonPressed = true;
   buttonPressStart = millis();

   // Capture the state at the exact moment the press began.
   buttonStateAtPress = state;

   Serial.println("BUTTON DOWN");

   // -------------------------------------------------
   // WOMEN SAFETY BUTTON
   // -------------------------------------------------
   // The button is an active trigger only in NORMAL.
   // During SETTLING and VERIFYING the MPU6500 alone controls
   // accident verification, so button processing is intentionally
   // ignored in those states.
   if (state == NORMAL) {
     startWomenSafetyEmergency();
   }

   return;
 }

 // ---------------------------------------------------
 // BUTTON RELEASED
 // ---------------------------------------------------
 if (
   stableButtonState == HIGH &&
   buttonPressed
 ) {
   buttonPressed = false;

   unsigned long duration =
     millis() - buttonPressStart;

   Serial.print("BUTTON UP: ");
   Serial.print(duration);
   Serial.println(" ms");

   // Only a press that STARTED during accident
   // emergency can be counted toward 3 short presses.
   if (
     buttonStateAtPress == EMERGENCY_ACTIVE &&
     state == EMERGENCY_ACTIVE
   ) {
     if (
       duration >= SHORT_MIN &&
       duration <= SHORT_MAX
     ) {
       processShortPress();
     } else {
       Serial.println("NOT A SHORT PRESS");
     }
   }

   buttonStateAtPress = NORMAL;
 }
}

// =====================================================
// TEMPORARY STATES
// =====================================================

void updateTemporaryStates() {

 // ---------------------------------------------------
 // WOMEN SAFETY EMERGENCY
 // ---------------------------------------------------
 if (state == WOMEN_SAFETY_EMERGENCY) {

   unsigned long elapsed =
     millis() - womenSafetyStart;

   if (elapsed >= WOMEN_SAFETY_TIME) {

     Serial.println();
     Serial.println("================================");
     Serial.println("WOMEN SAFETY 1 MINUTE COMPLETE");
     Serial.println("RETURNING TO NORMAL");
     Serial.println("NO ESP32 RESTART");
     Serial.println("================================");


     // Return to NORMAL in software only.
     // Do NOT reboot the ESP32: BLE connections must remain alive.
     resetSystem();
   }

   return;
 }

 // ---------------------------------------------------
 // SHORT INFORMATION STATES
 // ---------------------------------------------------
 if (
   state == ACCIDENT_CANCELLED ||
   state == NOT_BADLY_INJURED ||
   state == NO_RESPONSE
 ) {

   if (
     millis() - temporaryStateStart >= 2000
   ) {

     Serial.println();
     Serial.println("================================");
     Serial.println("TEMPORARY STATE COMPLETE");
     Serial.println("RETURNING TO NORMAL");
     Serial.println("NO ESP32 RESTART");
     Serial.println("================================");

     // Return to NORMAL in software only.
     // Keep BLE, GPS hardware and the ESP32 running.
     resetSystem();
   }

   return;
 }
}

// =====================================================
// BLUETOOTH COMMANDS - NON BLOCKING
// =====================================================

void processBluetoothCommand(String command) {
 command.trim();

 if (command.length() == 0) {
   return;
 }

 Serial.print("Received BLE command: ");
 Serial.println(command);

 if (command == "HELLO_SECURE360") {
   // Flutter sends HELLO immediately after notifications are enabled.
   // The TX characteristic is shared by all clients, so notify() broadcasts
   // to every subscribed phone. We therefore send the CURRENT system event,
   // not an unconditional NORMAL event. This prevents a newly connected
   // phone from resetting an emergency screen on phones already connected.
   bleNotificationsReady = true;
   Serial.print("BLE NOTIFICATIONS READY; connected clients: ");
   Serial.println(connectedClientCount);

   sendBLELine("ACK");

   switch (state) {
     case EMERGENCY_ACTIVE:
       sendBLELine("SECURE360_EVENT|ACCIDENT_EMERGENCY");
       break;

     case WOMEN_SAFETY_EMERGENCY:
       sendBLELine("SECURE360_EVENT|WOMEN_SAFETY_EMERGENCY");
       break;

     case ACCIDENT_CANCELLED:
       sendBLELine("SECURE360_EVENT|ACCIDENT_CANCELLED");
       break;

     case NOT_BADLY_INJURED:
       sendBLELine("SECURE360_EVENT|ACCIDENT_NOT_BADLY_INJURED");
       break;

     case NO_RESPONSE:
       sendBLELine("SECURE360_EVENT|ACCIDENT_NO_RESPONSE");
       break;

     case NORMAL:
     case SETTLING:
     case VERIFYING:
     default:
       sendBLELine("SECURE360_EVENT|NORMAL");
       break;
   }
 }

 else if (command == "PING") {
   sendBLELine("PONG");
 }

 else if (command == "SOS_ON") {
   // Flutter SEND SOS directly triggers the Women Safety emergency.
   // There is intentionally NO LED action and NO SOS_OFF command.
   if (state == NORMAL) {
     startWomenSafetyEmergency();
     sendBLELine("WOMEN_SAFETY_ON_OK");
   }
   else {
     sendBLELine("WOMEN_SAFETY_BUSY");
   }
 }

 else {
   sendBLELine("UNKNOWN_COMMAND");
 }
}

// BLE commands are delivered through Secure360RxCallbacks::onWrite().
// This function is intentionally kept as a compatibility wrapper for the
// existing main loop/state-machine structure.
void updateBluetoothCommands() {
 // Nothing to poll here. BLE RX writes are handled asynchronously by the
 // characteristic callback above.
}

// =====================================================
// GPS
// =====================================================
// GPS remains a separate stream using the existing colon-based
// protocol that Flutter's GPSService already understands.

// GPS is now event-triggered. There is intentionally NO periodic
// sendGPS() call in loop(). The one-shot emergency snapshot is sent
// by sendEmergencyGPSSnapshot().

// =====================================================

// =====================================================
// ACCIDENT DETECTION STATE MACHINE
// =====================================================

void updateAccidentDetection() {

 // Keep the MPU sample rate at 100 Hz. This is fast enough for impact
 // detection while avoiding unnecessary I2C traffic.
 if (millis() - lastMPURead < MPU_READ_INTERVAL) {
   return;
 }
 lastMPURead = millis();

 // These states do not require MPU reads. During SETTLING and VERIFYING,
 // The MPU remains mandatory during SETTLING and VERIFYING.
 if (
   state == WOMEN_SAFETY_EMERGENCY ||
   state == EMERGENCY_ACTIVE ||
   state == ACCIDENT_CANCELLED ||
   state == NOT_BADLY_INJURED ||
   state == NO_RESPONSE
 ) {
   return;
 }

 // ---------------------------------------------------
 // MPU CURRENTLY UNAVAILABLE
 // ---------------------------------------------------
 if (!mpuConnected) {
   // A failed MPU during NORMAL should already have armed the watchdog
   // after its bounded recovery failed. Do not perform uncontrolled
   // background retries here.
   if (state != SETTLING && state != VERIFYING) {
     return;
   }

   // The accident decision is paused until the MPU is valid again.
   pauseImpactVerificationForI2CFault();

   if (impactI2CRecoveryAttempts >= MAX_IMPACT_I2C_RECOVERY_ATTEMPTS) {
     // Never use the watchdog during impact confirmation. Also never leave
     // the state machine stuck forever. The 3G impact was already detected,
     // so if the MPU remains unrecoverable after two bounded recovery
     // attempts, use the conservative safety fallback: treat the accident
     // as confirmed and start the emergency path.
     if (impactI2CFaultPaused &&
         millis() - impactI2CFaultSince >= IMPACT_I2C_FAULT_MAX_WAIT_MS) {
       Serial.println();
       Serial.println("================================");
       Serial.println("MPU6500 I2C FAULT PERSISTED");
       Serial.println("2 RECOVERY ATTEMPTS FAILED");
       Serial.println("NO WATCHDOG DURING IMPACT");
       Serial.println("SAFETY FALLBACK: ACCIDENT CONFIRMED");
       Serial.println("================================");

       // Clear the pause bookkeeping before entering emergency.
       impactI2CFaultPaused = false;
       impactI2CFaultSince = 0;
       startEmergency();
     }
     return;
   }

   if (millis() < nextImpactI2CRecoveryAttempt) {
     return;
   }

   impactI2CRecoveryAttempts++;

   Serial.print("IMPACT I2C RECOVERY ATTEMPT ");
   Serial.print(impactI2CRecoveryAttempts);
   Serial.print("/");
   Serial.println(MAX_IMPACT_I2C_RECOVERY_ATTEMPTS);

   // One bus recovery + one MPU reinitialization/verification is one
   // recovery attempt. There are never more than two for one fault run.
   recoverI2CBus();

   if (initializeMPU()) {
     mpuConnected = true;
     mpuReadFailures = 0;
     nextImpactI2CRecoveryAttempt = 0;
     resumeImpactVerificationAfterI2CRecovery();

     Serial.println("IMPACT STATE: MPU RECOVERED");
     Serial.println("I2C VERIFICATION: OK");
   }
   else {
     nextImpactI2CRecoveryAttempt =
       millis() + IMPACT_I2C_RECOVERY_COOLDOWN_MS;

     Serial.println("IMPACT STATE: MPU RECOVERY FAILED");
     Serial.println("NO WATCHDOG DURING IMPACT VERIFICATION");
   }

   return;
 }

 int16_t ax, ay, az;
 int16_t gx, gy, gz;

 // ---------------------------------------------------
 // I2C READ
 // ---------------------------------------------------
 // IMPORTANT: readMPU() owns the retry policy. There is deliberately NO
 // second retry loop here. That prevents the old "RETRY #1, RETRY #1..."
 // pattern and keeps the maximum transaction count predictable.
 bool mpuReadOK = readMPU(
   ax, ay, az,
   gx, gy, gz
 );

 if (!mpuReadOK) {
   Serial.println();
   Serial.println("================================");
   Serial.println("MPU6500 I2C READ FAILED");
   Serial.println("2 RETRIES FAILED - STARTING I2C RECOVERY");
   Serial.println("================================");

   mpuConnected = false;
   mpuReadFailures = 0;

   if (state == SETTLING || state == VERIFYING) {
     // MPU data is mandatory during accident confirmation. Pause the
     pauseImpactVerificationForI2CFault();

     if (impactI2CRecoveryAttempts < MAX_IMPACT_I2C_RECOVERY_ATTEMPTS &&
         millis() >= nextImpactI2CRecoveryAttempt) {
       impactI2CRecoveryAttempts++;

       Serial.print("IMPACT I2C RECOVERY ATTEMPT ");
       Serial.print(impactI2CRecoveryAttempts);
       Serial.print("/");
       Serial.println(MAX_IMPACT_I2C_RECOVERY_ATTEMPTS);

       recoverI2CBus();

       if (initializeMPU()) {
         mpuConnected = true;
         mpuReadFailures = 0;
         nextImpactI2CRecoveryAttempt = 0;
         resumeImpactVerificationAfterI2CRecovery();

         Serial.println("MPU6500 RECOVERED");
         Serial.println("I2C VERIFICATION: OK");
       }
       else {
         nextImpactI2CRecoveryAttempt =
           millis() + IMPACT_I2C_RECOVERY_COOLDOWN_MS;

         Serial.println("MPU6500 RECOVERY VERIFICATION FAILED");
         Serial.println("IMPACT STATE PRESERVED - NO WATCHDOG");
       }
     }
     else if (impactI2CRecoveryAttempts >= MAX_IMPACT_I2C_RECOVERY_ATTEMPTS) {
       Serial.println("MAX IMPACT I2C RECOVERY ATTEMPTS REACHED");
       Serial.println("NO WATCHDOG - WAITING FOR BOUNDED SAFETY FALLBACK");
     }

     return;
   }

   // NORMAL state: one bounded recovery. If recovery + MPU verification
   // fail, the I2C watchdog is the final safety net.
   recoverI2CBus();

   if (initializeMPU()) {
     mpuConnected = true;
     mpuReadFailures = 0;

     Serial.println("MPU6500 RECOVERED");
     Serial.println("I2C VERIFICATION: OK");
   }
   else {
     Serial.println("MPU6500 RECOVERY VERIFICATION FAILED");
     armI2CWatchdog();
   }

   return;
 }

 // A valid MPU read means the sensor is healthy again. Clear only the
 // transient read counter. Impact recovery-attempt history is kept for
 // the current accident run so repeated faults cannot create an endless
 // recovery loop.
 mpuReadFailures = 0;

 float accelX = ax / 4096.0;
 float accelY = ay / 4096.0;
 float accelZ = az / 4096.0;

 float accelerationMagnitude =
   sqrt(
     accelX * accelX +
     accelY * accelY +
     accelZ * accelZ
   );

 float gyroX = gx / 131.0;
 float gyroY = gy / 131.0;
 float gyroZ = gz / 131.0;

 float gyroMagnitude =
   sqrt(
     gyroX * gyroX +
     gyroY * gyroY +
     gyroZ * gyroZ
   );

 float orientationChange = 0;

 if (baselineReady) {
   orientationChange =
     calculateOrientationChange(
       accelX,
       accelY,
       accelZ
     );
 }

 // ---------------------------------------------------
 // NORMAL
 // ---------------------------------------------------

 if (state == NORMAL) {
   if (
     accelerationMagnitude >=
     IMPACT_THRESHOLD_G
   ) {
     startImpactVerification();
     return;
   }
 }

 // ---------------------------------------------------
 // SETTLING
 // ---------------------------------------------------

 if (state == SETTLING) {
   unsigned long elapsed =
     millis() - impactTime;

   if (elapsed < SETTLE_TIME) {
     // MPU6500. The static impact screen remains visible by itself.
     return;
   }

   // Build baseline AFTER impact has settled.
   baselineSumX += accelX;
   baselineSumY += accelY;
   baselineSumZ += accelZ;

   baselineSampleCount++;

   if (
     baselineSampleCount >=
     BASELINE_SAMPLES
   ) {
     baselineX =
       baselineSumX /
       baselineSampleCount;

     baselineY =
       baselineSumY /
       baselineSampleCount;

     baselineZ =
       baselineSumZ /
       baselineSampleCount;

     baselineReady = true;

     Serial.println();
     Serial.println("POST-IMPACT BASELINE READY");
     Serial.println("RUNNING EDGE IMPULSE FALL/STAND CLASSIFIER");

     eiInferenceSucceeded = runSecure360EdgeImpulse(eiFallConfidence);
     eiFallAccepted = eiInferenceSucceeded &&
                      (eiFallConfidence >= EI_FALL_CONFIDENCE_THRESHOLD);

     if (eiInferenceSucceeded && eiFallAccepted) {
       Serial.println("AI RESULT: FALL CLASSIFICATION ACCEPTED");
     }
     else if (eiInferenceSucceeded) {
       Serial.println("AI RESULT: FALL NOT CONFIRMED (STAND/LOW FALL SCORE)");
       Serial.println("AI IS SUPPORTING EVIDENCE ONLY; IT CANNOT CANCEL A HIGH-G IMPACT");
     }
     else {
       // Fail-safe: an inference error must not erase a real high-G event.
       Serial.println("AI UNAVAILABLE: CONTINUING WITH IMPACT + SENSOR VERIFICATION");
     }

     // Always run the complete 30-second recovery check after a 3g trigger.
     // A Stand label alone is not proof that the rider has recovered.
     state = VERIFYING;
     verificationStart = millis();
     playAudioTrack(2);

     movementCandidate = false;
     movementScore = 0;
     consecutiveMovementSamples = 0;
     movementStart = 0;

     Serial.println("30 SEC RECOVERY VERIFICATION STARTED");
     Serial.println("RECOVERY REQUIRES AT LEAST TWO SENSOR SIGNALS");

   }

   return;
 }

 // ---------------------------------------------------
 // VERIFYING
 // ---------------------------------------------------

 if (state == VERIFYING) {
   unsigned long elapsed =
     millis() - verificationStart;

   float accelerationDeviation =
     fabs(
       accelerationMagnitude - 1.0
     );

   bool accelerationMovement =
     accelerationDeviation >=
     ACCEL_MOVEMENT_THRESHOLD;

   bool gyroMovement =
     gyroMagnitude >=
     GYRO_MOVEMENT_THRESHOLD;

   bool orientationMovement =
     orientationChange >=
     ORIENTATION_CHANGE_THRESHOLD;

   int score = 0;

   if (accelerationMovement) score++;
   if (gyroMovement) score++;
   if (orientationMovement) score++;

   movementScore = score;

   // At least TWO independent signals.
   if (score >= 2) {
     consecutiveMovementSamples++;

     if (!movementCandidate) {
       movementCandidate = true;
       movementStart = millis();

       Serial.println(
         "MOVEMENT CANDIDATE"
       );
     }
   }
   else {
     consecutiveMovementSamples = 0;
     movementCandidate = false;
     movementStart = 0;
   }

   // Confirm actual recovery movement.
   if (
     movementCandidate &&
     consecutiveMovementSamples >=
     REQUIRED_MOVEMENT_SAMPLES &&
     millis() - movementStart >=
     MOVEMENT_CONFIRM_TIME
   ) {
     Serial.println();
     Serial.println("================================");
     Serial.println("REAL RECOVERY MOVEMENT CONFIRMED");
     Serial.println("FAN/SMALL NOISE NOT ACCEPTED");
     Serial.println("ACCIDENT CANCELLED");
     Serial.println("RETURNING TO NORMAL");
     Serial.println("================================");

     state = ACCIDENT_CANCELLED;
     temporaryStateStart = millis();

     eventTransferStatus = "TRANSFERRING";

     bool sent =
       sendEmergencyBluetoothEvent(
         "ACCIDENT_CANCELLED"
       );

     if (sent) {
       Serial.println("ACCIDENT CANCELLED EVENT: SENT");
     } else {
       Serial.println("ACCIDENT CANCELLED EVENT: NOT SENT");
     }

     return;
   }

   // sensor used to decide whether the accident is real.

   // 30 seconds completed.
   if (elapsed >= VERIFY_TIME) {
     Serial.println();
     Serial.println("================================");
     Serial.println("30 SECOND VERIFICATION COMPLETE");
     Serial.println("NO CONFIRMED RECOVERY MOVEMENT");
     Serial.println("ACCIDENT CONFIRMED");
     Serial.println("================================");

     startEmergency();
     return;
   }

   return;
 }

 // ---------------------------------------------------
 // EMERGENCY
 // ---------------------------------------------------

 if (state == EMERGENCY_ACTIVE) {
   unsigned long elapsed =
     millis() - emergencyStart;

   if (
     pressCount > 0 &&
     millis() - firstPressTime >
     THREE_PRESS_TIMEOUT
   ) {
     pressCount = 0;
     firstPressTime = 0;

     Serial.println(
       "3-PRESS SEQUENCE TIMEOUT"
     );
   }


   if (elapsed >= EMERGENCY_TIME) {
     Serial.println();
     Serial.println("================================");
     Serial.println("2 MINUTES EXPIRED");
     Serial.println("NO RESPONSE");
     Serial.println("RETURNING TO NORMAL");
     Serial.println("================================");

     state = NO_RESPONSE;
     temporaryStateStart = millis();

     eventTransferStatus = "TRANSFERRING";

     bool sent =
       sendEmergencyBluetoothEvent(
         "ACCIDENT_NO_RESPONSE"
       );

     if (sent) {
       Serial.println("NO-RESPONSE EVENT: SENT");
     } else {
       Serial.println("NO-RESPONSE EVENT: NOT SENT");
     }

     return;
   }
 }
}

// =====================================================
// SETUP
// =====================================================

void setup() {
 Serial.begin(115200);
 delay(500);

 printResetReason();

 pinMode(
   BUTTON_PIN,
   INPUT_PULLUP
 );

// ---------------------------------------------------
 // I2C
 // ---------------------------------------------------

 Wire.begin(
   SDA_PIN,
   SCL_PIN
 );

 Wire.setClock(100000);
 Wire.setTimeOut(I2C_TIMEOUT_MS);

 delay(100);

 // ---------------------------------------------------
 // MPU6500
 // IMPORTANT:
 // We use the SAME direct I2C method as the tested
 // standalone MPU code.
 // NO mpu.testConnection() is used.
 // ---------------------------------------------------

 if (!initializeMPU()) {
   mpuConnected = false;

   Serial.println(
     "MPU6500 NOT FOUND"
   );


   while (true) {
     delay(1000);
   }
 }

 mpuConnected = true;

 Serial.println(
   "MPU6500 CONNECTED"
 );

 // ---------------------------------------------------
 // DFPLAYER MINI
 // Audio failure must not stop the safety firmware.
 // ---------------------------------------------------
 initializeDFPlayer();

 // ---------------------------------------------------
 // BLUETOOTH / BLE
 // ---------------------------------------------------

 initSecure360BLE();

 // ---------------------------------------------------
 // GPS
 // ---------------------------------------------------

 GPS.begin(
   GPS_BAUD,
   SERIAL_8N1,
   GPS_RX,
   GPS_TX
 );

 gpsUartActive = true;

 Serial.println(
   "GPS STARTED"
 );

 resetButtonSystem();

 Serial.println();
 Serial.println(
   "================================"
 );
 Serial.println(
   "SECURE360 READY"
 );
 Serial.println(
   "MPU6500: CONNECTED"
 );
 Serial.println(
   dfPlayerReady ? "DFPLAYER: READY" : "DFPLAYER: UNAVAILABLE"
 );
 Serial.println(
   "BUTTON: GPIO 27"
 );
 Serial.println(
   "ACCIDENT: 3G IMPACT"
 );
 Serial.println(
   "SETTLING: 1 SECOND"
 );
 Serial.println(
   "EDGE IMPULSE: FALL/STAND MODEL"
 );
 Serial.println("VERIFY: 30 SECONDS");
 Serial.println(
   "ACCIDENT EMERGENCY: 2 MINUTES"
 );
 Serial.println(
   "3 SHORT PRESSES: NOT BADLY INJURED"
 );
 Serial.println(
   "WOMEN SAFETY: 1 MINUTE"
 );
 Serial.println(
   "EMERGENCY BLE: ENABLED"
 );
 Serial.println(
   "FLUTTER SOS: WOMEN SAFETY"
 );
 Serial.println(
   "================================"
 );

 // Announce readiness only after the existing setup sequence completes.
 playAudioTrack(4);
}

// =====================================================
// MAIN LOOP
// =====================================================


void loop() {

 // IMPORTANT: there is no normal-operation watchdog feed here.
 // The I2C watchdog is armed only after I2C recovery and verification
 // both fail. Once armed, this loop intentionally stops feeding it so
 // the ESP32 performs a controlled reset.

 // BLE connection state is handled by BLE callbacks.
 // RX commands are handled by Secure360RxCallbacks::onWrite().

 // Physical button is needed only in NORMAL (women safety) and
 // EMERGENCY_ACTIVE (3-short-press response).
 // SETTLING/VERIFYING/WOMEN_SAFETY do not process the button.
 if (
   state == NORMAL ||
   state == EMERGENCY_ACTIVE
 ) {
   updateButton();
 }

 // Accident state machine.
 updateAccidentDetection();

 // Non-blocking Bluetooth commands.
 updateBluetoothCommands();

 // Temporary state handling.
 updateTemporaryStates();

 // GPS is parsed ONLY after an accident/women-safety trigger.
 // This function is bounded and non-blocking.
 updateEmergencyGPSCapture();

 // Service queued DFPlayer audio without blocking the safety state machine.
 updateDFPlayerAudio();

 // Give ESP32 background/Bluetooth tasks CPU time.
 yield();
}


