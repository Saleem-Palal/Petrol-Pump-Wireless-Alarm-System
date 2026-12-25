const {onValueWritten} = require("firebase-functions/v2/database");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {logger} = require("firebase-functions");
const admin = require("firebase-admin");

admin.initializeApp();

/*
 * Makes every signed-in phone ring when a button is pressed, and stops the
 * ring when the alarm ends. The message carries data only, so the app itself
 * rings with its loud repeating siren even when it is closed. A repeat write
 * of the same alarm (such as a horn answering) sends nothing. This function
 * needs the Blaze plan and must run in the same region as the database.
 */
exports.notifyAlarm = onValueWritten(
  {
    ref: "/stations/{stationId}/alarm",
    region: "us-central1",
  },
  async (event) => {
    const before = event.data.before.val() || {};
    const after = event.data.after.val() || {};
    const started =
      after.active === true &&
      !(before.active === true && before.seq === after.seq);
    const stopped = before.active === true && after.active !== true;
    if (!started && !stopped) {
      return;
    }

    const stationId = event.params.stationId;
    const buttonId = after.buttonId ?? "";
    try {
      await admin.messaging().send({
        topic: `station-${stationId}-alarms`,
        data: {
          stationId: String(stationId),
          buttonId: String(buttonId),
          buttonLabel: String(after.buttonLabel || `Button ${buttonId}`),
          seq: String(after.seq ?? ""),
          drill: String(after.drill === true),
          type: started ? "alarm_start" : "alarm_stop",
        },
        android: {
          priority: "high",
          // A phone that was off for longer than the alarm must not ring late.
          ttl: 5 * 60 * 1000,
        },
      });
    } catch (error) {
      logger.error("The alarm alert could not be sent.", error);
      throw error;
    }
  },
);

// The phone treats a central board as offline after this long without news.
const CENTRAL_OFFLINE_MS = 3 * 60 * 1000;

/*
 * Sends a quiet notice. The key is the same for the same problem, so a newer
 * notice replaces the older one on the phone.
 */
async function sendNotice(stationId, key, title, body) {
  await admin.messaging().send({
    topic: `station-${stationId}-alarms`,
    data: {type: "notice", key, title, body},
    android: {priority: "high"},
  });
}

/*
 * Tells phones once when a button battery becomes low or a speaker goes
 * offline. Later writes of the same problem do not send another notice.
 */
exports.notifyProblems = onValueWritten(
  {
    ref: "/stations/{stationId}/station",
    region: "us-central1",
  },
  async (event) => {
    const before = event.data.before.val() || {};
    const after = event.data.after.val() || {};
    const stationId = event.params.stationId;
    const find = (list, id) =>
      Object.values(list || {}).find((item) => item && item.id === id) || {};

    for (const button of Object.values(after.buttons || {})) {
      if (!button || button.batteryLow !== true) {
        continue;
      }
      if (find(before.buttons, button.id).batteryLow === true) {
        continue;
      }
      const name = button.name || `Button ${button.id}`;
      await sendNotice(stationId, `button-${button.id}-battery`,
        `${name}: battery about to die`, "Charge it now.");
    }
    for (const speaker of Object.values(after.speakers || {})) {
      const wasOnline = speaker && find(before.speakers, speaker.id).online;
      if (speaker && speaker.online === false && wasOnline === true) {
        await sendNotice(stationId, `speaker-${speaker.id}`,
          `Speaker ${speaker.id} is offline`, "Check its power.");
      }
    }
  },
);

/*
 * Checks every five minutes that the central board is still online, and
 * tells phones once when it is not.
 */
exports.checkCentral = onSchedule("every 5 minutes", async () => {
  const stations = (await admin.database().ref("stations").get()).val() || {};
  for (const [stationId, station] of Object.entries(stations)) {
    if (!station.heartbeat) {
      continue;
    }
    const offline = Date.now() - station.heartbeat > CENTRAL_OFFLINE_MS;
    if (offline === (station.centralOffline === true)) {
      continue;
    }
    await admin.database().ref(`stations/${stationId}/centralOffline`).set(offline);
    logger.info(`${stationId} central board offline: ${offline}`);
    if (offline) {
      await sendNotice(stationId, "central", "Central ESP32 is offline",
        "Phones will not hear a new alarm until its internet is back. Check its power and Wi-Fi.");
    }
  }
});
