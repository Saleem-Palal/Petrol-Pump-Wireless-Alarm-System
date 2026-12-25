/*
 * Petrol pump panic button (ESP-01).
 *
 * The board sleeps until the button resets it. Every start, whatever the
 * reason, means "sound the alarm". It repeats the message until the central
 * board answers, blinks the result, and sleeps again.
 *
 * Connecting the battery is also a start, so it sounds the alarm too.
 *
 * The blue light on the ESP-01 says:
 *   on            sending
 *   1 long blink  the central board got it
 *   3 slow blinks nobody answered
 *   then 15 fast blinks if the battery is nearly empty
 *
 * Board: Generic ESP8266 Module, 1MB flash, Flash Mode DIO, 80 MHz.
 * Set NODE_ID to 1, 2, 3, 4, or 5 before uploading to each button.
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

// ---- Per-button settings. Change NODE_ID for each of the five boards. ----
static const uint8_t NODE_ID = 1;
static const char *CENTRAL_MAC = "FF:FF:FF:FF:FF:FF";

// The buck converter holds the ESP-01 at about 3.1 V. When the battery is
// nearly empty the converter cannot hold that any more and the voltage drops.
// The serial monitor prints the reading. If a full battery reads close to
// this number, lower it a little.
static const uint16_t LOW_SUPPLY_MV = 2950;

static const uint32_t GIVE_UP_MS = 30000;
// ESP-01S has its blue light on GPIO2, the older ESP-01 on GPIO1. Both are used.
static const int LED_PIN_NEW = 2;
static const int LED_PIN_OLD = 1;

#include <ESP8266WiFi.h>
#include <espnow.h>

extern "C" {
#include <user_interface.h>
}

// Lets the chip measure its own supply. Nothing may be wired to the ADC pin.
ADC_MODE(ADC_VCC);

uint32_t pressSeq = 0;
volatile bool confirmed = false;

/*
 * Turns the blue light on or off. It is lit when the pin is low.
 */
void setLed(bool on) {
  digitalWrite(LED_PIN_NEW, on ? LOW : HIGH);
  digitalWrite(LED_PIN_OLD, on ? LOW : HIGH);
}

/*
 * Flashes the blue light a number of times.
 */
void blink(int times, int onMs, int offMs) {
  for (int count = 0; count < times; count++) {
    setLed(true);
    delay(onMs);
    setLed(false);
    delay(offMs);
  }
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
 * The central board answers once the horns have been told. Only an answer
 * to this exact press counts.
 */
void onReply(uint8_t *mac, uint8_t *data, uint8_t len) {
  (void)mac;
  if (len != sizeof(AlarmPacket)) {
    return;
  }
  AlarmPacket packet;
  memcpy(&packet, data, sizeof(packet));
  if (packet.version == ALARM_PROTOCOL_VERSION && packet.token == ALARM_TOKEN &&
      packet.type == MSG_ACK && packet.nodeId == 0 && packet.seq == pressSeq) {
    confirmed = true;
  }
}

/*
 * Sleeps until the button resets the chip. There is no timer wake.
 */
void sleepUntilPressed() {
  setLed(false);
  pinMode(LED_PIN_NEW, INPUT);
  pinMode(LED_PIN_OLD, INPUT);
  ESP.deepSleep(0);
  delay(1000);
}

/*
 * Starts the radio on the fixed channel. No WiFi network is joined.
 */
bool startRadio(uint8_t centralMac[6]) {
  WiFi.persistent(false);
  WiFi.mode(WIFI_STA);
  WiFi.disconnect();
  wifi_set_channel(ESPNOW_CHANNEL);
  if (esp_now_init() != 0) {
    return false;
  }
  esp_now_set_self_role(ESP_NOW_ROLE_COMBO);
  esp_now_register_recv_cb(onReply);
  return esp_now_add_peer(centralMac, ESP_NOW_ROLE_COMBO, ESPNOW_CHANNEL, NULL, 0) == 0;
}

/*
 * Repeats the same press until the central board answers. The number stays
 * the same, so the central board counts one press.
 */
void sendAlarm(uint8_t centralMac[6], uint16_t millivolts, bool batteryLow) {
  // A true random number, so two presses can never look like the same one.
  pressSeq = (RANDOM_REG32 ^ micros()) & 0x7FFFFFFFUL;
  if (pressSeq == 0) {
    pressSeq = 1;
  }
  AlarmPacket packet = {};
  packet.version = ALARM_PROTOCOL_VERSION;
  packet.type = MSG_ALARM_START;
  packet.nodeId = NODE_ID;
  packet.info = batteryLow ? 1 : 0;
  packet.token = ALARM_TOKEN;
  packet.seq = pressSeq;
  packet.durationSec = ALARM_DURATION_SEC;
  packet.millivolts = millivolts;

  uint32_t started = millis();
  while (!confirmed && (millis() - started) < GIVE_UP_MS) {
    esp_now_send(centralMac, (uint8_t *)&packet, sizeof(packet));
    // Fast at first. Slower after three seconds, with a random gap so two
    // buttons pressed together do not keep talking over each other.
    uint32_t gap = (millis() - started) < 3000 ? 40 : 200;
    gap += RANDOM_REG32 % 30;
    uint32_t sentAt = millis();
    while (!confirmed && (millis() - sentAt) < gap) {
      delay(1);
    }
  }
}

/*
 * Runs at every button press: sends the alarm first, then shows the result
 * with the light, then goes back to sleep.
 */
void setup() {
  digitalWrite(LED_PIN_NEW, LOW);
  pinMode(LED_PIN_NEW, OUTPUT);
  uint16_t millivolts = ESP.getVcc();
  bool batteryLow = millivolts < LOW_SUPPLY_MV;

  uint8_t centralMac[6];
  bool macReady = parseMac(CENTRAL_MAC, centralMac);
  bool radioReady = macReady && startRadio(centralMac);
  if (radioReady) {
    sendAlarm(centralMac, millivolts, batteryLow);
  }

  // Printing waits until the alarm is out, so it cannot slow it down.
  Serial.begin(115200);
  Serial.printf("\nButton %u, supply %u mV%s\n", NODE_ID, millivolts, batteryLow ? " (battery low)" : "");
  if (!macReady) {
    Serial.println("Set CENTRAL_MAC to the central board address.");
  } else if (!radioReady) {
    Serial.println("Radio failed to start.");
  } else {
    Serial.println(confirmed ? "The central board got the alarm." : "The central board did not answer.");
  }
  Serial.flush();
  Serial.end();

  // GPIO1 is the serial pin, so it becomes a light only after the printing.
  digitalWrite(LED_PIN_OLD, HIGH);
  pinMode(LED_PIN_OLD, OUTPUT);
  setLed(false);
  delay(300);
  if (confirmed) {
    blink(1, 1000, 300);
  } else {
    blink(3, 500, 500);
  }
  if (batteryLow) {
    delay(500);
    blink(15, 80, 120);
  }
  sleepUntilPressed();
}

/*
 * Never reached in normal use. The board is asleep after setup.
 */
void loop() {
  sleepUntilPressed();
}
