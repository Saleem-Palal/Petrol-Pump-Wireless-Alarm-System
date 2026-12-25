# Wiring and power

One common ground runs through every board, the chargers, and the amplifiers. Do not power an ESP-01 from 5V.

Buttons, central board, and horns talk to each other directly on radio channel 1. They do not need a router or internet. Only the phone link does: the central board joins the station WiFi router for that, and the router must be set to channel 1. If the router is off or on another channel, the alarm still works but the phone is not told.

## Button node (ESP-01) — build five

Parts for each button: ESP-01, push button, LiPo battery, TP4056 charging module with battery protection, buck converter set to 3.1 V, two 10k resistors, and one 1 µF capacitor.

Power:

1. LiPo to the TP4056 battery pads (B+ and B-).
2. TP4056 output (OUT+ and OUT-) to the buck converter input.
3. Buck converter output to the ESP-01: plus to VCC and to CH_PD (also named EN), minus to GND.
4. Set the converter to 3.1 V before connecting the ESP-01. More than 3.6 V destroys it.

Push button, so that a long press also works at once:

1. 10k resistor from RST to 3.1 V.
2. 10k resistor from one leg of the push button to 3.1 V.
3. 1 µF capacitor between RST and that same leg.
4. The other leg of the push button to GND.

```
3.1V ---[10k]---+--- RST          3.1V ---[10k]---+
                |                                 |
                +-----------| |-------------------+--- push button --- GND
                           1 uF
```

The capacitor gives the ESP-01 one short reset when the button goes down, however long it is held. Without these three small parts the button can go straight from RST to GND. That works, but the ESP-01 is held off while the button is down, so the alarm starts only when the button is let go.

Leave GPIO0, GPIO2, TX, and RX unconnected. Ground GPIO0 only while uploading.

Blue light on the ESP-01. No extra LED is needed:

- On: sending.
- One long blink: the central board got the alarm.
- Three slow blinks: nobody answered.
- Then fifteen fast blinks: the battery is nearly empty. Charge it.

Battery warning. The ESP-01 measures its own supply. The buck converter holds 3.1 V until the battery is nearly empty, and then the voltage falls. Under 2.95 V the button reports a low battery to the app and with the fast blinks. This is a late warning, not a percentage, so charge soon after it. The button sleeps between presses, so the battery is checked only when it is pressed. Test every button once a month.

Battery life depends on two parts:

- The buck converter keeps drawing current while the ESP-01 sleeps. Choose one whose own (quiescent) current is under 0.1 mA and which works from a 3.3 V input. An LM2596 module does neither.
- The red power light on an ESP-01 is always on. Remove it, or its resistor.

Connecting the battery also sounds the alarm once. That is on purpose: any start counts as a press, so a press is never missed.

Flash an ESP-01 with a 3.3 V USB-serial adapter only. Tie GPIO0 to ground, reset the board, then upload. Board setting: Generic ESP8266 Module, 1MB flash, Flash Mode DIO, 80 MHz, upload speed 115200. Set `NODE_ID` to 1, 2, 3, 4, or 5 before each upload.

## Central board (ESP32)

An ESP32 dev board on the station WiFi. USB power is enough. The onboard LED on GPIO2 lights while the siren is active. Keep the antenna away from metal.

The phone on that same WiFi uses `pump-alarm.local`. In the Arduino IDE choose Tools, Partition Scheme, Huge APP (3MB No OTA/1MB SPIFFS). The program does not fit the default setting.

Copy the MAC address from the serial monitor at 115200 baud into the button sketch and the speaker sketch.

## Speaker node (ESP32 + DFPlayer + TPA3116) — build two

12V SMPS feeds the TPA3116 power input directly. From that same 12V:

- One buck to 5V for the DFPlayer Mini VCC.
- One buck to 5V into the ESP32 dev board VIN, or 3.3V into a bare module's 3.3V pin.
- Tie every ground together: SMPS, both bucks, ESP32, DFPlayer, and amplifier.

DFPlayer serial, 9600 baud:

- ESP32 GPIO17 (TX) to DFPlayer RX through a 1k resistor.
- DFPlayer TX to ESP32 GPIO16 (RX) through a divider: 1k from DFPlayer TX to GPIO16, and 2k from GPIO16 to ground. The module TX is 5V and must not land directly on the ESP32 pin.

Audio:

- Use DFPlayer DAC_L (line out) into the TPA3116 input. Do not use SPK1 or SPK2. Those pins are the small onboard amp and will distort a 70W horn.
- ESP32 GPIO5 to the TPA3116 shutdown / mute pin. The sketch drives it high to play and low to shut the amp up. If your module is inverted, set `AMP_ON_LEVEL_HIGH` to false in the speaker sketch.

microSD for the DFPlayer, FAT32, file in the root of the card named exactly `0001.mp3`. Not in a folder. The horn loops that file for track 1.

The horns do not join WiFi.

Live voice, custom siren tracks, and updates over the internet are switched off for now. Their old wiring notes and code are in `extras_for_later`.

Set `SPEAKER_ID` to 1, upload, copy the MAC from serial, then set `SPEAKER_ID` to 2 and do it again. Paste both addresses into the central sketch.

Volume in the sketch starts at 20 out of 30. The phone can change it later. Raise it only after a quiet test. The horn is loud.
