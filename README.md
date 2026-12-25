# Petrol Pump Wireless Alarm

Five ESP-01 buttons tell a central ESP32 that someone pressed them. The central board starts both horn speakers over ESP-NOW and writes the alarm to Firebase. The Android app shows which button was pressed and can stop the siren, over the station Wi-Fi or over the internet. The horns also stop themselves after five minutes.

A button press still starts the horns when the internet or the router is down. The phone catches up when the link returns. The phone cannot silence the horns by itself: the stop goes to the central board, and the central board tells the speakers.

## What you edit before flashing

Open each sketch in the Arduino IDE. The folder name matches the file name.

| Sketch | Board | Change before upload |
| --- | --- | --- |
| [firmware/button_node/button_node.ino](firmware/button_node/button_node.ino) | Generic ESP8266 Module, 1MB, DIO | `NODE_ID` 1 to 5, and `CENTRAL_MAC` |
| [firmware/speaker_esp32/speaker_esp32.ino](firmware/speaker_esp32/speaker_esp32.ino) | ESP32 Dev Module | `SPEAKER_ID` 1 or 2, and `CENTRAL_MAC` |
| [firmware/central_esp32/central_esp32.ino](firmware/central_esp32/central_esp32.ino) | ESP32 Dev Module | WiFi, Firebase, both speaker MACs, button names |

Libraries, from the Arduino Library Manager:

- Speaker sketch: `DFRobotDFPlayerMini`
- Central sketch: `Firebase Arduino Client Library for ESP8266 and ESP32` by Mobizt

For the central board also choose Tools, Partition Scheme, Huge APP (3MB No OTA/1MB SPIFFS). The program does not fit the default setting.

ESP8266 and ESP32 board packages come from Boards Manager. The packet layout at the top of each sketch must stay identical. The shared station token is `ALARM_TOKEN`. ESP-NOW encryption is off because a mix of ESP8266 and ESP32 is unreliable with it.

`ESPNOW_CHANNEL` is 1 in every sketch. Only the central board joins the station router, and only for the phone link. Fix the router to channel 1, or change the constant in all three sketches and on the router together.

All boards must run sketches from the same version. After changing the packet layout, flash every board again.

## Setup order

1. Lock the router to channel 1.
2. Fill the WiFi and Firebase block in the central sketch. Create the Firebase project first if you have not (next section). Upload the central sketch and copy `Central MAC` from the serial monitor at 115200.
3. Paste that MAC into the button sketch and the speaker sketch.
4. Upload the speaker sketch with `SPEAKER_ID` 1. Copy `Speaker MAC`. Upload again with `SPEAKER_ID` 2. Copy that MAC too.
5. Paste both speaker MACs into the central sketch and upload it again.
6. Upload the button sketch five times. Change `NODE_ID` from 1 to 5. Flash each ESP-01 at 3.3V with GPIO0 held low.
7. Put `0001.mp3` in the root of each speaker microSD card. See [docs/WIRING.md](docs/WIRING.md).
8. Install the phone app. On the station Wi-Fi it works with no sign-in. For the internet, sign in under Settings as the manager, not as the device account.

Press a button. Both horns start, the phone shows that button, and Stop ends it early. With no stop, both horns go quiet at five minutes and the app returns to idle. A press on any button while the siren is already on starts a fresh five minutes and adds that button's name.

## Firebase

1. Create a project. Enable Authentication with email/password. Create a Realtime Database in the United States (`us-central1`). The Cloud Function region must match the database region.
2. Authentication users:
   - `device@petrol.local` — used only by the central board. Put this email and its password in the central sketch. Database rules allow this account to write the alarm and read stop commands.
   - A manager account — used on the phone. It can read the alarm and write a stop. It must not be the device email.
3. If you change the device email, change it in the central sketch, in [firebase/database.rules.json](firebase/database.rules.json), and in `deviceEmail` inside [app/lib/config.dart](app/lib/config.dart).
4. From the `firebase` folder, after `firebase login` and `firebase use --add`:

```bash
cd functions
npm install
cd ..
firebase deploy --only database,functions
```

Cloud Functions need the Blaze plan. Until the functions are deployed, the open app still rings, but a closed app does not.

There are three functions:

- `notifyAlarm` makes phones ring when a siren starts, and again if another button is pressed. It stops the ring when the alarm ends.
- `notifyProblems` sends a quiet notice when a button battery is low or a speaker goes offline.
- `checkCentral` looks every five minutes and sends a quiet notice when the central board is offline.

## Phone app

The app is in [app](app). It is for Android. The package name is `com.petrolpump.petrol_pump_alarm`. To run it, go to that folder:

```bash
flutter run
```

To see all screens without any boards, open Settings and turn on **Try with sample data**.

To use the internet and push alerts, connect your Firebase project. Pick the Android app with the package name above:

```bash
dart pub global activate flutterfire_cli
flutterfire configure
```

This replaces the placeholder values in [app/lib/firebase_options.dart](app/lib/firebase_options.dart) and `app/android/app/google-services.json`. Then sign in with the manager account under Settings.

Allow notifications, or the phone cannot ring. The ring uses the alarm volume of the phone. It repeats until the alarm ends, five minutes pass, or someone opens or swipes the notification. Battery and offline notices use a separate, quieter channel.

### How the phone connects

| Choice in Settings | What it does |
| --- | --- |
| Auto | Uses the station Wi-Fi first, then the internet |
| Direct Wi-Fi Only | Never uses the internet |
| Internet Only | Never uses the station Wi-Fi |

The Wi-Fi address is `pump-alarm.local`. If that does not work on your phone, type the IP address that the central board prints in the serial monitor. The Wi-Fi addresses the app uses are listed at the top of [app/lib/services/wifi_service.dart](app/lib/services/wifi_service.dart).

Anyone on the station Wi-Fi can stop the siren, because Direct Wi-Fi has no password of its own. Do not give this Wi-Fi password to customers.

### Drill mode

Drill mode marks presses as a drill, and phones stay quiet. **The horns still sound**, because a real emergency can happen during a drill. It turns itself off after 30 minutes.

### Sounds

Sounds added in the app only play on that phone, as a preview. To change the horn sound, copy your file to both speaker SD cards and name it `0001.mp3`.

### Update checks

The app only checks for new versions. Install new board programs with a USB cable. To turn the check on, put a file like [updates/manifest.json](updates/manifest.json) online and set its link as `updateListUrl` in [app/lib/config.dart](app/lib/config.dart). Raise the version there and in the sketch together.

### Where things are

- `lib/screens/`: one folder for each screen
- `lib/services/`: Wi-Fi, Firebase, notifications, saved settings
- `lib/models/`: what a button, speaker and alarm look like
- `lib/widgets/`: shared parts, such as the header and bottom bar

## How a stop is judged

The app writes `action: stop` and the sequence number of the alarm on screen. The central board obeys it only when that sequence is the siren that is sounding now. An old stop cannot cancel the next emergency. The horns ignore a stop that does not match the alarm they are playing.

Each horn also stops itself five minutes after it started, even if the central board never sends the stop.

## Battery warning

A button measures its supply at every press. When the battery is nearly empty, the blue light on the ESP-01 blinks fast fifteen times and the app shows a warning. The app cannot show a real percentage or a live Connected state with the parts in use now, because the ESP-01 sleeps and cannot measure the battery itself. It shows Sleeping and the last battery result instead. A sleeping button cannot report, so press each one once a month as a test.

## Switched off for now

Live voice, custom siren tracks, and updates over the internet are off. The old firmware and pages are in [extras_for_later](extras_for_later). Voice also needs the `record` package back in `pubspec.yaml`, in a version that builds: 5.2.1 did not.

## What was not run here

The sketches compile, the app builds, and its automatic tests pass. Nothing has been tried yet on real boards, a real phone, or a live Firebase project. Wiring details are in [docs/WIRING.md](docs/WIRING.md).
