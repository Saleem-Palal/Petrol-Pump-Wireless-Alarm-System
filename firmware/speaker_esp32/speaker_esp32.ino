/*
 * Petrol pump horn (ESP32 + DFPlayer Mini + TPA3116).
 *
 * Upload this same sketch to both speaker boards. Set SPEAKER_ID to 1 for
 * the first horn and 2 for the second. The horn listens to the central board
 * over ESP-NOW only. It never joins WiFi, so the router and the internet
 * cannot affect it. It stops itself after five minutes at the latest.
 *
 * Board: ESP32 Dev Module.
 * Library: DFRobotDFPlayerMini (Library Manager).
 * Paste CENTRAL_MAC from the central board's serial monitor.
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

// ---- Per-speaker settings. Change SPEAKER_ID before the second upload. ----
static const uint8_t SPEAKER_ID = 1;
static const char *CENTRAL_MAC = "FF:FF:FF:FF:FF:FF";
static const int DF_TRACK = 1;
static const int DF_RX_PIN = 16;
static const int DF_TX_PIN = 17;
static const int AMP_MUTE_PIN = 5;
static const int STATUS_LED_PIN = 2;
// TPA3116 plays when the shutdown pin is high. Set false if your module is inverted.
static const bool AMP_ON_LEVEL_HIGH = true;
static const uint8_t DEFAULT_VOLUME = 20;
static const uint8_t MIN_VOLUME = 10;
static const uint16_t FIRMWARE_VERSION = 110;  // 110 means 1.1.0
static const uint32_t STATUS_EVERY_MS = 10000;

#include <WiFi.h>
#include <esp_now.h>
#include <esp_wifi.h>
#include <DFRobotDFPlayerMini.h>

DFRobotDFPlayerMini player;
QueueHandle_t packetQueue = nullptr;
uint8_t centralMac[6] = {0, 0, 0, 0, 0, 0};
bool centralMacReady = false;
bool playerReady = false;
bool hornOn = false;
bool testOnly = false;
bool playbackWanted = false;
uint8_t hornVolume = DEFAULT_VOLUME;
uint32_t playingSeq = 0;
uint32_t lastTestSeq = 0;
uint32_t hornDeadlineMs = 0;
uint32_t lastPlayerTryMs = 0;
uint32_t lastStatusMs = 0;

/*
 * Turns the small light on the board on or off.
 */
void setStatusLed(bool on) {
  digitalWrite(STATUS_LED_PIN, on ? HIGH : LOW);
}

/*
 * Turns the amplifier on only while there is something to play, so the horn
 * does not hiss the rest of the time.
 */
void setHornPowered(bool on) {
  digitalWrite(AMP_MUTE_PIN, on == AMP_ON_LEVEL_HIGH ? HIGH : LOW);
}

/*
 * Turns a MAC copied from the serial monitor into six bytes. The placeholder
 * address is rejected.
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
 * Takes a command only from this station's central board. The radio callback
 * just stores it; the main loop does the work.
 */
void receivePacket(const uint8_t *mac, const uint8_t *data, int len) {
  if (!centralMacReady || len != (int)sizeof(AlarmPacket) || memcmp(mac, centralMac, 6) != 0) {
    return;
  }
  AlarmPacket packet;
  memcpy(&packet, data, sizeof(packet));
  if (packet.version != ALARM_PROTOCOL_VERSION || packet.token != ALARM_TOKEN) {
    return;
  }
  xQueueSend(packetQueue, &packet, 0);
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
 * Tells the central board this horn did what it was asked.
 */
void sendAck(uint32_t seq, uint8_t answeredType) {
  AlarmPacket ack = {};
  ack.version = ALARM_PROTOCOL_VERSION;
  ack.type = MSG_ACK;
  ack.nodeId = (uint8_t)(10 + SPEAKER_ID);
  ack.info = answeredType;
  ack.token = ALARM_TOKEN;
  ack.seq = seq;
  esp_now_send(centralMac, (uint8_t *)&ack, sizeof(ack));
}

/*
 * Says "I am here" every ten seconds, so the phone can show this horn as
 * ready before there is an alarm.
 */
void sendStatus() {
  if (!centralMacReady || (lastStatusMs != 0 && (millis() - lastStatusMs) < STATUS_EVERY_MS)) {
    return;
  }
  lastStatusMs = millis();
  AlarmPacket status = {};
  status.version = ALARM_PROTOCOL_VERSION;
  status.type = MSG_STATUS;
  status.nodeId = (uint8_t)(10 + SPEAKER_ID);
  status.info = playerReady ? 1 : 0;
  status.token = ALARM_TOKEN;
  status.durationSec = FIRMWARE_VERSION;
  esp_now_send(centralMac, (uint8_t *)&status, sizeof(status));
}

/*
 * Connects to the DFPlayer. Tried again every five seconds until it answers.
 */
bool tryStartPlayer() {
  if (playerReady) {
    return true;
  }
  if (lastPlayerTryMs != 0 && (millis() - lastPlayerTryMs) < 5000) {
    return false;
  }
  if (!player.begin(Serial2, true, true)) {
    lastPlayerTryMs = millis();
    Serial.println("DFPlayer is not answering. Check power, the SD card, and the serial wires.");
    return false;
  }
  player.volume(hornVolume);
  player.stop();
  playerReady = true;
  Serial.println("DFPlayer ready.");
  return true;
}

/*
 * Stops the sound and switches the amplifier off.
 */
void silenceHorn() {
  hornOn = false;
  testOnly = false;
  playbackWanted = false;
  if (playerReady) {
    player.stop();
  }
  setHornPowered(false);
  setStatusLed(false);
}

/*
 * Loops 0001.mp3. If the player is not ready yet, the loop starts it later.
 */
void playSiren() {
  setHornPowered(true);
  setStatusLed(true);
  playbackWanted = !playerReady;
  if (playerReady) {
    player.volume(hornVolume);
    player.loop(DF_TRACK);
  }
}

/*
 * Sets the volume, but never below the safe minimum.
 */
void useVolume(uint8_t volume) {
  hornVolume = constrain(volume, MIN_VOLUME, (uint8_t)30);
}

/*
 * Starts the siren, or keeps it going longer when another button is pressed.
 * The central board repeats this message during the alarm, so a horn that
 * lost power joins in when it comes back.
 */
void startHorn(const AlarmPacket *packet) {
  if (packet->seq == playingSeq) {
    // A repeat. Answer if the siren is sounding. Do not restart it if the
    // alarm was already stopped.
    if (hornOn && !testOnly && !playbackWanted) {
      sendAck(packet->seq, MSG_ALARM_START);
    }
    return;
  }
  uint16_t seconds = packet->durationSec;
  if (seconds == 0 || seconds > ALARM_DURATION_SEC) {
    seconds = ALARM_DURATION_SEC;
  }
  bool alreadySounding = hornOn && !testOnly;
  playingSeq = packet->seq;
  hornOn = true;
  testOnly = false;
  hornDeadlineMs = millis() + ((uint32_t)seconds * 1000UL);
  if (!alreadySounding) {
    useVolume(packet->info);
    playSiren();
  }
  if (!playbackWanted) {
    sendAck(packet->seq, MSG_ALARM_START);
  }
  Serial.println("Horn on.");
}

/*
 * The central board always sends its newest decision last, so its stop is
 * final. Remembering the number keeps a late copy of the start from
 * switching the siren on again.
 */
void stopHorn(const AlarmPacket *packet) {
  playingSeq = packet->seq;
  if (hornOn) {
    silenceHorn();
    Serial.println("Horn stopped by the central board.");
  }
  sendAck(packet->seq, MSG_ALARM_STOP);
}

/*
 * Plays for a few seconds. A real siren is never replaced by a test.
 */
void startTest(const AlarmPacket *packet) {
  if ((hornOn && !testOnly) || packet->seq == lastTestSeq) {
    return;
  }
  lastTestSeq = packet->seq;
  uint16_t seconds = constrain(packet->durationSec, (uint16_t)1, (uint16_t)10);
  testOnly = true;
  hornOn = true;
  hornDeadlineMs = millis() + ((uint32_t)seconds * 1000UL);
  useVolume(packet->info);
  playSiren();
  Serial.println("Horn test started.");
}

/*
 * Starts, stops or tests the horn, as the central board asked.
 */
void handlePacket(const AlarmPacket *packet) {
  if (packet->type == MSG_ALARM_START) {
    startHorn(packet);
  } else if (packet->type == MSG_ALARM_STOP) {
    stopHorn(packet);
  } else if (packet->type == MSG_TEST) {
    startTest(packet);
  }
}

/*
 * Starts ESP-NOW on the fixed channel. The horn stays there for good.
 */
void startRadio() {
  WiFi.persistent(false);
  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(false);
  esp_wifi_set_ps(WIFI_PS_NONE);
  esp_wifi_set_channel(ESPNOW_CHANNEL, WIFI_SECOND_CHAN_NONE);
  // Read after the radio is on. Before that the address reads as all zeros.
  Serial.print("Speaker MAC: ");
  Serial.println(WiFi.macAddress());
  if (esp_now_init() != ESP_OK) {
    Serial.println("Radio failed to start. Restarting.");
    delay(1000);
    ESP.restart();
  }
  if (centralMacReady) {
    esp_now_peer_info_t peer = {};
    memcpy(peer.peer_addr, centralMac, 6);
    peer.channel = 0;
    peer.encrypt = false;
    if (esp_now_add_peer(&peer) != ESP_OK) {
      Serial.println("Could not address the central board.");
    }
  }
  esp_now_register_recv_cb(onEspNowRecv);
}

/*
 * Starts the radio and the sound player.
 */
void setup() {
  pinMode(STATUS_LED_PIN, OUTPUT);
  pinMode(AMP_MUTE_PIN, OUTPUT);
  setStatusLed(false);
  setHornPowered(false);
  Serial.begin(115200);
  delay(200);
  Serial.println();
  Serial.print("Speaker ");
  Serial.println(SPEAKER_ID);
  if (SPEAKER_ID != 1 && SPEAKER_ID != 2) {
    Serial.println("Set SPEAKER_ID to 1 or 2.");
  }
  centralMacReady = parseMac(CENTRAL_MAC, centralMac);
  if (!centralMacReady) {
    Serial.println("Set CENTRAL_MAC to the central board address.");
  }

  packetQueue = xQueueCreate(16, sizeof(AlarmPacket));
  startRadio();
  Serial2.begin(9600, SERIAL_8N1, DF_RX_PIN, DF_TX_PIN);
  player.setTimeOut(800);
  tryStartPlayer();
}

/*
 * Plays, stops at five minutes, and keeps trying the player if it was not
 * ready at power-on.
 */
void loop() {
  AlarmPacket packet;
  if (xQueueReceive(packetQueue, &packet, pdMS_TO_TICKS(10)) == pdTRUE) {
    handlePacket(&packet);
  }

  sendStatus();

  if (hornOn && (int32_t)(millis() - hornDeadlineMs) >= 0) {
    Serial.println(testOnly ? "Horn test finished." : "Horn stopped after five minutes.");
    silenceHorn();
  }

  if (!playerReady && tryStartPlayer() && hornOn && playbackWanted) {
    playSiren();
    if (!testOnly) {
      sendAck(playingSeq, MSG_ALARM_START);
    }
  }
}
