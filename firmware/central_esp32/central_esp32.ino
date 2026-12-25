/*
 * Petrol pump alarm coordinator (ESP32).
 *
 * Three jobs run side by side:
 *   alarmTask  buttons and horns over ESP-NOW. Never waits for anything else.
 *   cloudTask  Firebase, so the phone rings when there is internet.
 *   loop       station WiFi and the phone page on the local network.
 *
 * Buttons and horns need no router. Only the phone link uses the station
 * WiFi, and that WiFi must be on channel 1. This board stays on channel 1
 * even when the router is off, so it always hears the buttons.
 *
 * Board: ESP32 Dev Module.
 * Partition Scheme: Huge APP (3MB No OTA/1MB SPIFFS).
 * Library: "Firebase Arduino Client Library for ESP8266 and ESP32" by Mobizt.
 *
 * PACKET LAYOUT — keep this block identical in all three sketches.
 */

static const uint8_t ALARM_PROTOCOL_VERSION = 3;
static const uint8_t MSG_ALARM_START = 1;
static const uint8_t MSG_ALARM_STOP = 2;
static const uint8_t MSG_ACK = 3;
static const uint8_t MSG_TEST = 5;
static const uint8_t MSG_STATUS = 6;
static const uint8_t ESPNOW_CHANNEL = 1;
static const uint32_t ALARM_TOKEN = 0xA5C3F17EUL;
static const uint16_t ALARM_DURATION_SEC = 300;

typedef struct __attribute__((packed)) {
  uint8_t version;
  uint8_t type;
  uint8_t nodeId;  // 0 central, 1-5 buttons, 11-12 horns
  uint8_t info;    // button start: 1 = battery low. horn start/test: volume. ack: type being answered. horn status: 1 = SD card OK
  uint32_t token;
  uint32_t seq;
  uint16_t durationSec;
  uint16_t millivolts;
} AlarmPacket;

static_assert(sizeof(AlarmPacket) == 16, "Alarm packet size drifted");

// ---- Station settings. Replace every CHANGE_ME value before upload. ----
static const char *WIFI_SSID = "STATION_WIFI";
static const char *WIFI_PASSWORD = "CHANGE_ME";
static const char *FIREBASE_API_KEY = "CHANGE_ME";
static const char *FIREBASE_DATABASE_URL = "https://CHANGE_ME-default-rtdb.firebaseio.com";
static const char *DEVICE_EMAIL = "device@petrol.local";
static const char *DEVICE_PASSWORD = "CHANGE_ME";
static const char *STATION_ID = "petrol-1";
static const char *SPEAKER_1_MAC = "FF:FF:FF:FF:FF:FF";
static const char *SPEAKER_2_MAC = "FF:FF:FF:FF:FF:FF";
static const char *BUTTON_LABELS[5] = {
    "Button 1", "Button 2", "Button 3", "Button 4", "Button 5"};
static const char *MDNS_NAME = "pump-alarm";
static const char *FIRMWARE_VERSION = "1.1.0";

static const int STATUS_LED_PIN = 2;
static const uint8_t DEFAULT_VOLUME = 20;
static const uint8_t MIN_VOLUME = 10;                  // A real alarm can never be set to silent.
static const uint32_t SPEAKER_RETRY_MS = 250;          // Horn has not answered yet.
static const uint32_t SPEAKER_REPEAT_MS = 2000;        // Horn answered. Repeated in case it restarts.
static const uint32_t STOP_RETRY_BUDGET_MS = 30000;
static const uint32_t CLOUD_RETRY_MS = 2000;
static const uint32_t STREAM_RESTART_MS = 3000;
static const uint32_t WIFI_RETRY_MS = 30000;
static const uint32_t WIFI_JOIN_MS = 12000;
static const uint32_t SPEAKER_LOST_MS = 35000;         // A horn reports every 10 seconds.
static const uint32_t DRILL_LIMIT_MS = 1800000UL;      // Drill mode ends by itself after 30 minutes.
static const uint32_t HEARTBEAT_MS = 30000;
static const uint64_t COMMAND_MAX_AGE_MS = 120000ULL;

#include <WiFi.h>
#include <esp_now.h>
#include <esp_wifi.h>
#include <sys/time.h>
#include <WebServer.h>
#include <ESPmDNS.h>
#include <LittleFS.h>
#include <Preferences.h>
#include <Firebase_ESP_Client.h>
#include "addons/TokenHelper.h"

enum RunPhase {
  PHASE_IDLE = 0,
  PHASE_RINGING = 1,
  PHASE_STOPPING = 2
};

struct RadioMessage {
  uint8_t mac[6];
  AlarmPacket packet;
};

struct ButtonRecord {
  char name[24];
  uint16_t millivolts;
  bool batteryLow;
  uint64_t lastPressEpoch;
};

struct HistoryRecord {
  uint8_t buttonId;
  bool drill;
  uint32_t seq;
  uint64_t pressedAt;
  uint64_t stoppedAt;
  char stoppedBy[32];
  bool used;
};

struct PhoneCommand {
  char action[32];
  char text[32];
  int id;
  int number;
  uint64_t issuedAt;
};

// Everything in this block is shared between the tasks. Hold the lock.
SemaphoreHandle_t stateLock = nullptr;
RunPhase phase = PHASE_IDLE;
bool alarmActive = false;
uint8_t alarmButtonId = 0;
uint8_t pressedMask = 0;
uint32_t alarmSeq = 0;
uint32_t alarmEndsAtMs = 0;
uint32_t stopUntilMs = 0;
uint32_t lastSeqByNode[5] = {0, 0, 0, 0, 0};
bool startAck[2] = {false, false};
bool stopAck[2] = {false, false};
uint32_t lastSpeakerTryMs[2] = {0, 0};
bool speakerDue[2] = {false, false};
ButtonRecord buttonState[5];
HistoryRecord historyRows[16];
uint8_t hornVolume = DEFAULT_VOLUME;
bool hornTesting = false;
uint32_t testUntilMs = 0;
bool speakerOnline[2] = {false, false};
bool speakerSdOk[2] = {false, false};
uint16_t speakerVersion[2] = {0, 0};
uint32_t speakerSeenMs[2] = {0, 0};
bool drillMode = false;       // Only changes labels and the phone ring. The horns always sound.
uint32_t drillUntilMs = 0;
bool alarmDrill = false;
uint32_t alarmVersion = 1;    // Goes up on every change the phone must see.
uint32_t stationVersion = 1;
bool historyUnsaved = false;
uint8_t batteryUnsavedMask = 0;

class StateGuard {
 public:
  StateGuard() { xSemaphoreTakeRecursive(stateLock, portMAX_DELAY); }
  ~StateGuard() { xSemaphoreGiveRecursive(stateLock); }
};

// Set once in setup.
uint8_t speakerMac[2][6];
bool speakerMacReady[2] = {false, false};
QueueHandle_t radioQueue = nullptr;
QueueHandle_t commandQueue = nullptr;
String alarmPath;
String commandPath;
String stationPath;
String heartbeatPath;

FirebaseData cloudData;
FirebaseData streamData;
FirebaseAuth auth;
FirebaseConfig firebaseConfig;
volatile bool streamNeedsRestart = false;

WebServer phoneServer(80);
Preferences stationPrefs;
uint64_t lastCommandAt = 0;

/* ------------------------------ Small helpers ------------------------------ */

/*
 * Turns a MAC copied from a speaker's serial monitor into six bytes. The
 * placeholder address is rejected.
 */
bool parseMac(const char *text, uint8_t out[6]) {
  unsigned int bytes[6];
  if (sscanf(text, "%x:%x:%x:%x:%x:%x", &bytes[0], &bytes[1], &bytes[2], &bytes[3], &bytes[4], &bytes[5]) != 6) {
    return false;
  }
  bool anySet = false;
  for (int index = 0; index < 6; index++) {
    if (bytes[index] > 255) {
      return false;
    }
    out[index] = (uint8_t)bytes[index];
    if (out[index] != 0x00 && out[index] != 0xFF) {
      anySet = true;
    }
  }
  return anySet;
}

/*
 * Copies text into a fixed space and drops characters that would break the
 * JSON the phone reads.
 */
void copyLabel(char *dest, size_t length, const char *source) {
  size_t used = 0;
  while (source != nullptr && source[used] != '\0' && used + 1 < length) {
    char letter = source[used];
    if (letter == '"' || letter == '\\' || (uint8_t)letter < 32) {
      letter = ' ';
    }
    dest[used] = letter;
    used++;
  }
  dest[used] = '\0';
}

/*
 * Reads one quoted or plain value from a small JSON object the phone sent.
 */
bool jsonStringField(const String &json, const char *key, String &out) {
  String fieldKey = String("\"") + key + "\"";
  int fieldAt = json.indexOf(fieldKey);
  if (fieldAt < 0) {
    return false;
  }
  int colon = json.indexOf(':', fieldAt + fieldKey.length());
  if (colon < 0) {
    return false;
  }
  int first = colon + 1;
  while (first < (int)json.length() && (json[first] == ' ' || json[first] == '"')) {
    first++;
  }
  int last = first;
  while (last < (int)json.length() && json[last] != '"' && json[last] != ',' && json[last] != '}') {
    last++;
  }
  out = json.substring(first, last);
  out.trim();
  return out.length() > 0;
}

/*
 * Writes a very large number as text.
 */
String u64Text(uint64_t value) {
  char buffer[24];
  snprintf(buffer, sizeof(buffer), "%llu", (unsigned long long)value);
  return String(buffer);
}

/*
 * Current UTC time in milliseconds, or 0 when the clock is not set yet.
 */
uint64_t epochMsOrZero() {
  struct timeval timeValue;
  if (gettimeofday(&timeValue, nullptr) != 0 || timeValue.tv_sec < 1700000000) {
    return 0;
  }
  return ((uint64_t)timeValue.tv_sec * 1000ULL) + ((uint64_t)timeValue.tv_usec / 1000ULL);
}

/* --------------------------- Alarm: buttons, horns -------------------------- */

/*
 * Stores a radio message for the alarm task. Anything that is not from this
 * station is dropped here.
 */
void receivePacket(const uint8_t *mac, const uint8_t *data, int len) {
  if (len != (int)sizeof(AlarmPacket)) {
    return;
  }
  RadioMessage message;
  memcpy(message.mac, mac, 6);
  memcpy(&message.packet, data, sizeof(AlarmPacket));
  if (message.packet.version != ALARM_PROTOCOL_VERSION || message.packet.token != ALARM_TOKEN) {
    return;
  }
  xQueueSend(radioQueue, &message, 0);
}

#if ESP_ARDUINO_VERSION_MAJOR >= 3
/*
 * Runs when a radio message arrives (newer ESP32 package).
 */
void onEspNowRecv(const esp_now_recv_info_t *info, const uint8_t *data, int len) {
  receivePacket(info->src_addr, data, len);
}
#else
/*
 * Runs when a radio message arrives (older ESP32 package).
 */
void onEspNowRecv(const uint8_t *mac, const uint8_t *data, int len) {
  receivePacket(mac, data, len);
}
#endif

/*
 * Adds a board to the list this one can send to.
 */
bool addPeer(const uint8_t mac[6]) {
  if (esp_now_is_peer_exist(mac)) {
    return true;
  }
  esp_now_peer_info_t peer = {};
  memcpy(peer.peer_addr, mac, 6);
  peer.channel = 0;
  peer.encrypt = false;
  return esp_now_add_peer(&peer) == ESP_OK;
}

/*
 * Sends one radio message to one board.
 */
void sendPacket(const uint8_t mac[6], uint8_t type, uint8_t info, uint32_t seq, uint16_t seconds) {
  AlarmPacket packet = {};
  packet.version = ALARM_PROTOCOL_VERSION;
  packet.type = type;
  packet.nodeId = 0;
  packet.info = info;
  packet.token = ALARM_TOKEN;
  packet.seq = seq;
  packet.durationSec = seconds;
  esp_now_send(mac, (uint8_t *)&packet, sizeof(packet));
}

/*
 * Repeats the current order to the horns. A horn that has not answered hears
 * it four times a second. A horn that answered hears it every two seconds,
 * so one that loses power joins in again when it comes back.
 */
void tellSpeakers() {
  if (phase == PHASE_IDLE) {
    return;
  }
  bool ringing = phase == PHASE_RINGING;
  for (int index = 0; index < 2; index++) {
    if (!speakerMacReady[index] || (!ringing && stopAck[index])) {
      continue;
    }
    uint32_t gap = ringing && startAck[index] ? SPEAKER_REPEAT_MS : SPEAKER_RETRY_MS;
    if (!speakerDue[index] && (millis() - lastSpeakerTryMs[index]) < gap) {
      continue;
    }
    speakerDue[index] = false;
    lastSpeakerTryMs[index] = millis();
    if (ringing) {
      int32_t leftMs = (int32_t)(alarmEndsAtMs - millis());
      uint16_t seconds = leftMs > 0 ? (uint16_t)((leftMs + 999) / 1000) : 1;
      sendPacket(speakerMac[index], MSG_ALARM_START, hornVolume, alarmSeq, seconds);
    } else {
      sendPacket(speakerMac[index], MSG_ALARM_STOP, 0, alarmSeq, 0);
    }
  }
}

/*
 * Starts the five minutes. A press from any button while the siren is on
 * starts the five minutes again and adds that button's name on the phone.
 */
void beginAlarm(const AlarmPacket *packet) {
  int index = packet->nodeId - 1;
  if (phase != PHASE_RINGING) {
    pressedMask = 0;
  }
  pressedMask |= (uint8_t)(1 << index);
  phase = PHASE_RINGING;
  alarmActive = true;
  alarmButtonId = packet->nodeId;
  alarmSeq = packet->seq;
  alarmEndsAtMs = millis() + ((uint32_t)ALARM_DURATION_SEC * 1000UL);
  hornTesting = false;
  alarmDrill = drillMode;
  for (int horn = 0; horn < 2; horn++) {
    startAck[horn] = false;
    stopAck[horn] = false;
    speakerDue[horn] = true;
  }
  tellSpeakers();
  digitalWrite(STATUS_LED_PIN, HIGH);

  uint64_t nowEpoch = epochMsOrZero();
  ButtonRecord *button = &buttonState[index];
  button->millivolts = packet->millivolts;
  button->batteryLow = packet->info == 1;
  button->lastPressEpoch = nowEpoch;
  batteryUnsavedMask |= (uint8_t)(1 << index);
  for (int row = 15; row > 0; row--) {
    historyRows[row] = historyRows[row - 1];
  }
  historyRows[0] = {};
  historyRows[0].used = true;
  historyRows[0].buttonId = packet->nodeId;
  historyRows[0].drill = alarmDrill;
  historyRows[0].seq = packet->seq;
  historyRows[0].pressedAt = nowEpoch;
  historyUnsaved = true;
  alarmVersion++;
  stationVersion++;
}

/*
 * Ends the alarm and keeps telling the horns until both have answered.
 */
void beginStop(const char *stoppedBy) {
  phase = PHASE_STOPPING;
  alarmActive = false;
  stopUntilMs = millis() + STOP_RETRY_BUDGET_MS;
  for (int horn = 0; horn < 2; horn++) {
    stopAck[horn] = false;
    speakerDue[horn] = true;
  }
  tellSpeakers();
  digitalWrite(STATUS_LED_PIN, LOW);

  uint64_t nowEpoch = epochMsOrZero();
  for (int row = 0; row < 16; row++) {
    if (!historyRows[row].used || historyRows[row].stoppedBy[0] != '\0') {
      continue;
    }
    historyRows[row].stoppedAt = nowEpoch;
    copyLabel(historyRows[row].stoppedBy, sizeof(historyRows[row].stoppedBy), stoppedBy);
  }
  historyUnsaved = true;
  alarmVersion++;
  stationVersion++;
}

/*
 * A phone stop counts only for the alarm that is sounding now. An old stop
 * must never cancel a new emergency.
 */
bool requestStop(uint32_t seq, const char *stoppedBy) {
  StateGuard guard;
  if (phase != PHASE_RINGING || seq == 0 || seq != alarmSeq) {
    return false;
  }
  beginStop(stoppedBy != nullptr && stoppedBy[0] != '\0' ? stoppedBy : "phone");
  return true;
}

/*
 * Notes a horn's answer. A start answer cannot be mistaken for a stop answer.
 */
void noteSpeakerAck(const AlarmPacket *packet) {
  int index = packet->nodeId - 11;
  if (index < 0 || index > 1 || alarmSeq == 0 || packet->seq != alarmSeq) {
    return;
  }
  if (phase == PHASE_RINGING && packet->info == MSG_ALARM_START && !startAck[index]) {
    startAck[index] = true;
    alarmVersion++;
  } else if (phase == PHASE_STOPPING && packet->info == MSG_ALARM_STOP) {
    stopAck[index] = true;
  }
}

/*
 * A horn says it is here, and whether its SD card works.
 */
void noteSpeakerStatus(const AlarmPacket *packet) {
  int index = packet->nodeId - 11;
  if (index < 0 || index > 1) {
    return;
  }
  bool sdOk = packet->info == 1;
  if (!speakerOnline[index] || speakerSdOk[index] != sdOk || speakerVersion[index] != packet->durationSec) {
    stationVersion++;
  }
  speakerOnline[index] = true;
  speakerSdOk[index] = sdOk;
  speakerVersion[index] = packet->durationSec;
  speakerSeenMs[index] = millis();
}

/*
 * Decides what to do with a message. A button press starts the horns before
 * anything else.
 */
void handleRadio(const RadioMessage *message) {
  const AlarmPacket *packet = &message->packet;
  if (packet->type == MSG_ACK) {
    StateGuard guard;
    noteSpeakerAck(packet);
    return;
  }
  if (packet->type == MSG_STATUS) {
    StateGuard guard;
    noteSpeakerStatus(packet);
    return;
  }
  if (packet->type != MSG_ALARM_START || packet->nodeId < 1 || packet->nodeId > 5) {
    return;
  }
  bool isNew = false;
  {
    StateGuard guard;
    uint32_t *lastSeq = &lastSeqByNode[packet->nodeId - 1];
    if (*lastSeq != packet->seq) {
      *lastSeq = packet->seq;
      isNew = true;
      beginAlarm(packet);
    }
  }
  // The horns were told first. Now the button may stop repeating.
  if (addPeer(message->mac)) {
    sendPacket(message->mac, MSG_ACK, MSG_ALARM_START, packet->seq, 0);
  }
  if (isNew) {
    Serial.printf("Alarm from button %u, supply %u mV%s\n", packet->nodeId, packet->millivolts,
                  packet->info == 1 ? " (battery low)" : "");
  }
}

/*
 * Watches the five minutes and the repeats to the horns.
 */
void serviceAlarmClock() {
  StateGuard guard;
  if (phase == PHASE_RINGING && (int32_t)(millis() - alarmEndsAtMs) >= 0) {
    beginStop("five-minute timer");
  }
  if (phase == PHASE_STOPPING) {
    bool firstDone = !speakerMacReady[0] || stopAck[0];
    bool secondDone = !speakerMacReady[1] || stopAck[1];
    if ((firstDone && secondDone) || (int32_t)(millis() - stopUntilMs) >= 0) {
      phase = PHASE_IDLE;
    }
  }
  if (hornTesting && (int32_t)(millis() - testUntilMs) >= 0) {
    hornTesting = false;
    stationVersion++;
  }
  if (drillMode && (int32_t)(millis() - drillUntilMs) >= 0) {
    drillMode = false;
    stationVersion++;
  }
  for (int index = 0; index < 2; index++) {
    if (speakerOnline[index] && (millis() - speakerSeenMs[index]) > SPEAKER_LOST_MS) {
      speakerOnline[index] = false;
      stationVersion++;
    }
  }
  tellSpeakers();
}

/*
 * Runs the alarm in its own task, so slow internet can never delay the horns.
 */
void alarmTask(void *unused) {
  (void)unused;
  RadioMessage message;
  for (;;) {
    if (xQueueReceive(radioQueue, &message, pdMS_TO_TICKS(10)) == pdTRUE) {
      handleRadio(&message);
    }
    serviceAlarmClock();
  }
}

/* ------------------------------ Phone documents ----------------------------- */

/*
 * The names of every button pressed in this alarm, such as "Shop + Tank".
 */
String pressedNames() {
  String names;
  for (int index = 0; index < 5; index++) {
    if ((pressedMask & (1 << index)) == 0) {
      continue;
    }
    if (names.length() > 0) {
      names += " + ";
    }
    names += buttonState[index].name;
  }
  return names;
}

/*
 * Writes the live alarm for the phone.
 */
String alarmJson() {
  StateGuard guard;
  uint64_t nowMs = epochMsOrZero();
  uint64_t endsAtMs = 0;
  uint64_t startedAtMs = 0;
  // Works without internet time, so the phone can count down offline too.
  int32_t leftMs = alarmActive ? (int32_t)(alarmEndsAtMs - millis()) : 0;
  leftMs = leftMs > 0 ? leftMs : 0;
  if (nowMs != 0 && alarmActive) {
    endsAtMs = nowMs + leftMs;
    startedAtMs = endsAtMs - ((uint64_t)ALARM_DURATION_SEC * 1000ULL);
  }
  String json = alarmActive ? "{\"active\":true" : "{\"active\":false";
  json += alarmDrill ? ",\"drill\":true" : ",\"drill\":false";
  json += ",\"remainingMs\":" + String((long)leftMs);
  json += ",\"buttonId\":" + String((int)alarmButtonId);
  json += ",\"buttonLabel\":\"" + pressedNames() + "\"";
  json += ",\"seq\":" + String((unsigned long)alarmSeq);
  json += ",\"startedAt\":" + u64Text(startedAtMs);
  json += ",\"endsAt\":" + u64Text(endsAtMs);
  json += startAck[0] ? ",\"speaker1Ok\":true" : ",\"speaker1Ok\":false";
  json += startAck[1] ? ",\"speaker2Ok\":true" : ",\"speaker2Ok\":false";
  json += ",\"updatedAt\":" + u64Text(nowMs) + "}";
  return json;
}

/*
 * Turns 110 into "1.1.0". Empty means the horn has not said.
 */
String versionText(uint16_t version) {
  if (version == 0) {
    return "";
  }
  return String(version / 100) + "." + String((version / 10) % 10) + "." + String(version % 10);
}

/*
 * Writes the buttons, speakers, history and settings for the phone.
 */
String stationJson() {
  StateGuard guard;
  String json;
  json.reserve(4096);
  json = "{\"buttons\":[";
  for (int index = 0; index < 5; index++) {
    const ButtonRecord &button = buttonState[index];
    json += index > 0 ? ",{\"id\":" : "{\"id\":";
    json += String(index + 1);
    json += ",\"name\":\"" + String(button.name) + "\"";
    json += ",\"millivolts\":" + String(button.millivolts);
    json += button.batteryLow ? ",\"batteryLow\":true" : ",\"batteryLow\":false";
    json += ",\"lastPressMs\":" + u64Text(button.lastPressEpoch) + "}";
  }
  json += "],\"history\":[";
  bool first = true;
  for (int row = 0; row < 16; row++) {
    const HistoryRecord &record = historyRows[row];
    if (!record.used || record.buttonId < 1 || record.buttonId > 5) {
      continue;
    }
    json += first ? "{\"buttonId\":" : ",{\"buttonId\":";
    first = false;
    json += String((int)record.buttonId);
    json += ",\"seq\":" + String((unsigned long)record.seq);
    json += record.drill ? ",\"drill\":true" : ",\"drill\":false";
    json += ",\"buttonName\":\"" + String(buttonState[record.buttonId - 1].name) + "\"";
    json += ",\"pressedAt\":" + u64Text(record.pressedAt);
    json += ",\"stoppedAt\":" + u64Text(record.stoppedAt);
    json += ",\"stoppedBy\":\"" + String(record.stoppedBy) + "\"}";
  }
  json += "],\"horns\":{\"sirenTrack\":1,\"volume\":" + String((int)hornVolume);
  json += hornTesting ? ",\"testing\":true" : ",\"testing\":false";
  json += "},\"speakers\":[";
  for (int index = 0; index < 2; index++) {
    json += index > 0 ? ",{\"id\":" : "{\"id\":";
    json += String(index + 1);
    json += speakerOnline[index] ? ",\"online\":true" : ",\"online\":false";
    json += speakerSdOk[index] ? ",\"sdOk\":true" : ",\"sdOk\":false";
    json += ",\"version\":\"" + versionText(speakerVersion[index]) + "\"}";
  }
  json += drillMode ? "],\"drillMode\":true" : "],\"drillMode\":false";
  json += ",\"centralVersion\":\"" + String(FIRMWARE_VERSION) + "\"}";
  return json;
}

/* ------------------------------ Station memory ------------------------------ */

/*
 * Loads names, volume and history after a restart.
 */
void loadStationMemory() {
  if (!LittleFS.begin(true)) {
    Serial.println("Storage did not start. The press log will not survive a restart.");
  }
  stationPrefs.begin("pump", false);
  for (int index = 0; index < 5; index++) {
    String number(index);
    String stored = stationPrefs.getString(("name" + number).c_str(), BUTTON_LABELS[index]);
    copyLabel(buttonState[index].name, sizeof(buttonState[index].name), stored.c_str());
    buttonState[index].millivolts = stationPrefs.getUShort(("mv" + number).c_str(), 0);
    buttonState[index].batteryLow = stationPrefs.getBool(("low" + number).c_str(), false);
  }
  hornVolume = constrain(stationPrefs.getUChar("volume", DEFAULT_VOLUME), MIN_VOLUME, (uint8_t)30);
  lastCommandAt = stationPrefs.getULong64("lastCmd", 0);
  File file = LittleFS.open("/history.bin", "r");
  if (file && file.size() == sizeof(historyRows)) {
    file.read((uint8_t *)historyRows, sizeof(historyRows));
  }
  if (file) {
    file.close();
  }
  for (int row = 0; row < 16; row++) {
    historyRows[row].stoppedBy[sizeof(historyRows[row].stoppedBy) - 1] = '\0';
    // The power went out during this alarm, so nobody is going to close it.
    if (historyRows[row].used && historyRows[row].stoppedBy[0] == '\0') {
      strcpy(historyRows[row].stoppedBy, "power loss");
      historyRows[row].stoppedAt = historyRows[row].pressedAt;
    }
  }
}

/*
 * Saves the press log and battery readings. Done here, not in the alarm
 * task, because writing to flash is slow.
 */
void saveStationMemory() {
  static HistoryRecord copy[16];
  uint16_t millivolts[5];
  bool low[5];
  bool saveHistory = false;
  uint8_t batteryMask = 0;
  {
    StateGuard guard;
    saveHistory = historyUnsaved;
    batteryMask = batteryUnsavedMask;
    historyUnsaved = false;
    batteryUnsavedMask = 0;
    memcpy(copy, historyRows, sizeof(copy));
    for (int index = 0; index < 5; index++) {
      millivolts[index] = buttonState[index].millivolts;
      low[index] = buttonState[index].batteryLow;
    }
  }
  if (saveHistory) {
    File file = LittleFS.open("/history.bin", "w");
    if (file) {
      file.write((const uint8_t *)copy, sizeof(copy));
      file.close();
    }
  }
  for (int index = 0; index < 5; index++) {
    if (batteryMask & (1 << index)) {
      String number(index);
      stationPrefs.putUShort(("mv" + number).c_str(), millivolts[index]);
      stationPrefs.putBool(("low" + number).c_str(), low[index]);
    }
  }
}

/* ------------------------------ Phone commands ------------------------------ */

/*
 * Saves a new name for one button.
 */
bool renameButton(int id, const char *name) {
  if (id < 1 || id > 5 || name == nullptr || name[0] == '\0') {
    return false;
  }
  char stored[24];
  copyLabel(stored, sizeof(stored), name);
  {
    StateGuard guard;
    strcpy(buttonState[id - 1].name, stored);
    stationVersion++;
  }
  stationPrefs.putString((String("name") + (id - 1)).c_str(), stored);
  return true;
}

/*
 * Puts all five default names back.
 */
void resetButtonNames() {
  for (int index = 0; index < 5; index++) {
    renameButton(index + 1, BUTTON_LABELS[index]);
  }
}

/*
 * Drill mode marks presses as a drill. The horns still sound, because a
 * real emergency can happen during a drill.
 */
void setDrillMode(bool on) {
  StateGuard guard;
  drillMode = on;
  drillUntilMs = millis() + DRILL_LIMIT_MS;
  stationVersion++;
}

/*
 * Saves the horn volume. It never goes below the safe minimum.
 */
void setVolume(int volume) {
  uint8_t safe = (uint8_t)constrain(volume, (int)MIN_VOLUME, 30);
  {
    StateGuard guard;
    hornVolume = safe;
    stationVersion++;
  }
  stationPrefs.putUChar("volume", safe);
}

/*
 * Sounds both horns for ten seconds, but never during a real alarm.
 */
bool startHornTest() {
  const uint16_t seconds = 10;
  uint32_t seq = esp_random() | 1;
  for (int attempt = 0; attempt < 3; attempt++) {
    {
      StateGuard guard;
      if (phase != PHASE_IDLE) {
        return attempt > 0;
      }
      if (attempt == 0) {
        hornTesting = true;
        testUntilMs = millis() + ((uint32_t)seconds * 1000UL);
        stationVersion++;
      }
      for (int index = 0; index < 2; index++) {
        if (speakerMacReady[index]) {
          sendPacket(speakerMac[index], MSG_TEST, hornVolume, seq, seconds);
        }
      }
    }
    delay(30);
  }
  return true;
}

/*
 * Runs a command that came through Firebase. Firebase sends the last command
 * again after every reconnect, so one that is old or already done is dropped.
 */
void applyCloudCommand(const PhoneCommand *command) {
  uint64_t nowMs = epochMsOrZero();
  if (command->issuedAt == 0 || command->issuedAt <= lastCommandAt) {
    return;
  }
  lastCommandAt = command->issuedAt;
  stationPrefs.putULong64("lastCmd", lastCommandAt);
  if (nowMs == 0 || nowMs > command->issuedAt + COMMAND_MAX_AGE_MS) {
    Serial.println("Ignored an old phone command.");
    return;
  }
  if (strcmp(command->action, "/buttons/name") == 0) {
    renameButton(command->id, command->text);
  } else if (strcmp(command->action, "/buttons/reset") == 0) {
    resetButtonNames();
  } else if (strcmp(command->action, "/drill") == 0) {
    setDrillMode(command->id == 1);
  } else if (strcmp(command->action, "/horns") == 0) {
    setVolume(command->number);
  } else if (strcmp(command->action, "/test") == 0) {
    startHornTest();
  }
}

/* --------------------------- Phone on the station WiFi --------------------------- */

/*
 * Phone asks to stop an alarm. Refused if that alarm is not the one sounding.
 */
void handleStop() {
  String body = phoneServer.arg("plain");
  String seqText;
  String who;
  jsonStringField(body, "alarmSeq", seqText);
  jsonStringField(body, "by", who);
  if (requestStop((uint32_t)seqText.toInt(), who.c_str())) {
    phoneServer.send(200, "text/plain", "ok");
  } else {
    phoneServer.send(409, "text/plain", "That alarm is no longer sounding.");
  }
}

/*
 * Phone asks to rename a button.
 */
void handleRename() {
  String body = phoneServer.arg("plain");
  String idText;
  String name;
  jsonStringField(body, "id", idText);
  jsonStringField(body, "name", name);
  if (renameButton(idText.toInt(), name.c_str())) {
    phoneServer.send(200, "text/plain", "ok");
  } else {
    phoneServer.send(400, "text/plain", "Enter a name for this button.");
  }
}

/*
 * Phone asks to change the horn volume.
 */
void handleHorns() {
  String volumeText;
  if (!jsonStringField(phoneServer.arg("plain"), "volume", volumeText)) {
    phoneServer.send(400, "text/plain", "Choose a volume.");
    return;
  }
  setVolume(volumeText.toInt());
  phoneServer.send(200, "text/plain", "ok");
}

/*
 * Phone asks to turn drill mode on or off.
 */
void handleDrill() {
  String onText;
  if (!jsonStringField(phoneServer.arg("plain"), "id", onText)) {
    phoneServer.send(400, "text/plain", "Say on or off.");
    return;
  }
  setDrillMode(onText.toInt() == 1);
  phoneServer.send(200, "text/plain", "ok");
}

/*
 * Phone asks for a horn test. Refused during a real alarm.
 */
void handleTest() {
  if (startHornTest()) {
    phoneServer.send(200, "text/plain", "ok");
  } else {
    phoneServer.send(409, "text/plain", "A real siren is sounding.");
  }
}

/* -------------------------------- Station WiFi ------------------------------- */

/*
 * Looks for the router on channel 1 only, so this board never leaves the
 * channel the buttons use. It does not look while an alarm is on.
 */
void serviceWifi() {
  static bool wasUp = false;
  static bool joining = false;
  static uint32_t joinStartedMs = 0;
  static uint32_t lastLookMs = 0;
  static bool looked = false;
  static bool mdnsStarted = false;

  bool up = WiFi.status() == WL_CONNECTED;
  if (up && WiFi.channel() != ESPNOW_CHANNEL) {
    Serial.println("The router moved off channel 1. Leaving it so the buttons still work.");
    WiFi.disconnect();
    esp_wifi_set_channel(ESPNOW_CHANNEL, WIFI_SECOND_CHAN_NONE);
    up = false;
  }
  if (up) {
    joining = false;
    if (!wasUp) {
      wasUp = true;
      Serial.print("Station WiFi is connected. Central IP: ");
      Serial.println(WiFi.localIP());
      if (!mdnsStarted) {
        mdnsStarted = MDNS.begin(MDNS_NAME);
      }
      configTime(0, 0, "pool.ntp.org", "time.nist.gov");
    }
    return;
  }
  if (wasUp) {
    wasUp = false;
    Serial.println("Station WiFi is down. Buttons and horns still work.");
    esp_wifi_set_channel(ESPNOW_CHANNEL, WIFI_SECOND_CHAN_NONE);
  }
  if (joining) {
    if ((millis() - joinStartedMs) >= WIFI_JOIN_MS) {
      joining = false;
      lastLookMs = millis();
      WiFi.disconnect();
      esp_wifi_set_channel(ESPNOW_CHANNEL, WIFI_SECOND_CHAN_NONE);
      Serial.println("The router was found but did not let this board in. Check the password.");
    }
    return;
  }
  if (looked && (millis() - lastLookMs) < WIFI_RETRY_MS) {
    return;
  }
  {
    StateGuard guard;
    if (phase != PHASE_IDLE) {
      return;
    }
  }
  looked = true;
  int found = WiFi.scanNetworks(false, true, false, 200, ESPNOW_CHANNEL, WIFI_SSID);
  lastLookMs = millis();
  if (found > 0) {
    uint8_t routerMac[6];
    memcpy(routerMac, WiFi.BSSID((uint8_t)0), 6);
    WiFi.begin(WIFI_SSID, WIFI_PASSWORD, ESPNOW_CHANNEL, routerMac);
    joining = true;
    joinStartedMs = millis();
  } else {
    Serial.println("Station WiFi was not found on channel 1. Buttons and horns still work.");
  }
  WiFi.scanDelete();
}

/*
 * Turns the radio on and fixes the channel. This must come before anything
 * that uses the network.
 */
void startRadio() {
  WiFi.persistent(false);
  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(false);
  WiFi.setSleep(false);
  esp_wifi_set_channel(ESPNOW_CHANNEL, WIFI_SECOND_CHAN_NONE);
  // Read after the radio is on. Before that the address reads as all zeros.
  Serial.print("Central MAC: ");
  Serial.println(WiFi.macAddress());
  Serial.println("Copy that address into the button sketch and the speaker sketch.");
  if (esp_now_init() != ESP_OK) {
    Serial.println("Radio failed to start. Restarting.");
    delay(1000);
    ESP.restart();
  }
  for (int index = 0; index < 2; index++) {
    if (speakerMacReady[index] && !addPeer(speakerMac[index])) {
      Serial.printf("Could not add speaker %d\n", index + 1);
    }
  }
  esp_now_register_recv_cb(onEspNowRecv);
}

/* ---------------------------------- Firebase --------------------------------- */

/*
 * Receives a command from the phone over the internet. A stop is applied at
 * once. It is safe to receive twice because it names its alarm.
 */
void onCommandStream(FirebaseStream data) {
  if (data.dataType() != "json") {
    return;
  }
  FirebaseJson json;
  json.setJsonData(data.stringData());
  FirebaseJsonData field;
  if (!json.get(field, "action")) {
    return;
  }
  String action = field.to<String>();
  if (action == "stop") {
    if (!json.get(field, "alarmSeq")) {
      return;
    }
    uint32_t seq = (uint32_t)field.to<int>();
    String who = json.get(field, "by") ? field.to<String>() : String("phone");
    requestStop(seq, who.c_str());
    return;
  }
  PhoneCommand command = {};
  copyLabel(command.action, sizeof(command.action), action.c_str());
  if (json.get(field, "issuedAt")) {
    command.issuedAt = (uint64_t)field.to<double>();
  }
  if (json.get(field, "body/id")) {
    command.id = field.to<int>();
  }
  if (json.get(field, "body/name")) {
    copyLabel(command.text, sizeof(command.text), field.to<String>().c_str());
  }
  command.number = DEFAULT_VOLUME;
  if (json.get(field, "body/volume")) {
    command.number = field.to<int>();
  }
  xQueueSend(commandQueue, &command, 0);
}

/*
 * Notes that the internet link went quiet, so it gets started again.
 */
void onStreamTimeout(bool timeout) {
  if (timeout) {
    streamNeedsRestart = true;
  }
}

/*
 * Sends one document to Firebase.
 */
bool publish(const String &path, const String &document) {
  FirebaseJson json;
  json.setJsonData(document);
  if (Firebase.RTDB.setJSON(&cloudData, path, &json)) {
    return true;
  }
  Serial.print("Firebase update failed: ");
  Serial.println(cloudData.errorReason());
  return false;
}

/*
 * Keeps Firebase up to date. This may wait on slow internet for many
 * seconds. That is fine here, because the alarm runs in its own task.
 */
void cloudTask(void *unused) {
  (void)unused;
  bool begun = false;
  bool streamStarted = false;
  bool clockWasSet = false;
  uint32_t lastStreamTryMs = millis() - STREAM_RESTART_MS;
  uint32_t alarmSent = 0;
  uint32_t stationSent = 0;
  uint32_t lastHeartbeatMs = millis() - HEARTBEAT_MS;
  for (;;) {
    delay(20);
    if (WiFi.status() != WL_CONNECTED) {
      continue;
    }
    if (!begun) {
      begun = true;
      Firebase.begin(&firebaseConfig, &auth);
      Firebase.reconnectWiFi(false);
    }
    if (!Firebase.ready()) {
      continue;
    }
    if (!clockWasSet && epochMsOrZero() != 0) {
      clockWasSet = true;
      StateGuard guard;
      alarmVersion++;
    }

    uint32_t alarmNow;
    uint32_t stationNow;
    {
      StateGuard guard;
      alarmNow = alarmVersion;
      stationNow = stationVersion;
    }
    // The alarm always goes first. That is what makes the phone ring.
    if (alarmNow != alarmSent) {
      if (!publish(alarmPath, alarmJson())) {
        delay(CLOUD_RETRY_MS);
        continue;
      }
      alarmSent = alarmNow;
    }

    if (streamNeedsRestart && streamStarted) {
      Firebase.RTDB.endStream(&streamData);
      streamStarted = false;
    }
    streamNeedsRestart = false;
    if (!streamStarted && (millis() - lastStreamTryMs) >= STREAM_RESTART_MS) {
      lastStreamTryMs = millis();
      streamStarted = Firebase.RTDB.beginStream(&streamData, commandPath);
      if (streamStarted) {
        Firebase.RTDB.setStreamCallback(&streamData, onCommandStream, onStreamTimeout);
      } else {
        Serial.print("Stop listener failed: ");
        Serial.println(streamData.errorReason());
      }
    }

    // Lets the phone see that this board is still online.
    if ((millis() - lastHeartbeatMs) >= HEARTBEAT_MS) {
      lastHeartbeatMs = millis();
      Firebase.RTDB.setTimestamp(&cloudData, heartbeatPath);
    }

    if (stationNow != stationSent) {
      if (publish(stationPath, stationJson())) {
        stationSent = stationNow;
      } else {
        delay(CLOUD_RETRY_MS);
      }
    }
  }
}

/* ------------------------------------ Start ----------------------------------- */

/*
 * Starts the alarm part first. Wi-Fi and internet come after it.
 */
void setup() {
  pinMode(STATUS_LED_PIN, OUTPUT);
  digitalWrite(STATUS_LED_PIN, LOW);
  Serial.begin(115200);
  delay(200);
  Serial.println();

  stateLock = xSemaphoreCreateRecursiveMutex();
  radioQueue = xQueueCreate(32, sizeof(RadioMessage));
  commandQueue = xQueueCreate(4, sizeof(PhoneCommand));
  speakerMacReady[0] = parseMac(SPEAKER_1_MAC, speakerMac[0]);
  speakerMacReady[1] = parseMac(SPEAKER_2_MAC, speakerMac[1]);
  if (!speakerMacReady[0] || !speakerMacReady[1]) {
    Serial.println("Set SPEAKER_1_MAC and SPEAKER_2_MAC before relying on both horns.");
  }
  loadStationMemory();

  // From here on a button press sounds the horns. Everything below is extra.
  startRadio();
  xTaskCreatePinnedToCore(alarmTask, "alarm", 6144, nullptr, 5, nullptr, 1);

  alarmPath = String("/stations/") + STATION_ID + "/alarm";
  commandPath = String("/stations/") + STATION_ID + "/command";
  stationPath = String("/stations/") + STATION_ID + "/station";
  heartbeatPath = String("/stations/") + STATION_ID + "/heartbeat";
  firebaseConfig.api_key = FIREBASE_API_KEY;
  firebaseConfig.database_url = FIREBASE_DATABASE_URL;
  firebaseConfig.token_status_callback = tokenStatusCallback;
  auth.user.email = DEVICE_EMAIL;
  auth.user.password = DEVICE_PASSWORD;
  xTaskCreatePinnedToCore(cloudTask, "cloud", 16384, nullptr, 1, nullptr, 1);

  phoneServer.on("/station", HTTP_GET, []() {
    phoneServer.send(200, "application/json", stationJson());
  });
  phoneServer.on("/alarm", HTTP_GET, []() {
    phoneServer.send(200, "application/json", alarmJson());
  });
  phoneServer.on("/stop", HTTP_POST, handleStop);
  phoneServer.on("/buttons/name", HTTP_POST, handleRename);
  phoneServer.on("/buttons/reset", HTTP_POST, []() {
    resetButtonNames();
    phoneServer.send(200, "text/plain", "ok");
  });
  phoneServer.on("/horns", HTTP_POST, handleHorns);
  phoneServer.on("/drill", HTTP_POST, handleDrill);
  phoneServer.on("/test", HTTP_POST, handleTest);
  phoneServer.begin();
}

/*
 * Looks after Wi-Fi, phone requests and saving. The alarm does not wait for
 * this.
 */
void loop() {
  serviceWifi();
  phoneServer.handleClient();
  PhoneCommand command;
  while (xQueueReceive(commandQueue, &command, 0) == pdTRUE) {
    applyCloudCommand(&command);
  }
  saveStationMemory();
  delay(2);
}
