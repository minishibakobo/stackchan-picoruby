# picoruby-stackchan-live

An experiment: the robot's camera as a live picture over BLE. No robot has run it.

`live_start(seconds, quality)` over dRuby starts the camera at up to 10 pictures a second and answers the PSM
(0xD1) to open an L2CAP channel on, once the number on the robot's screen has been entered; `live_stop` ends it, `live` answers the counts. The camera also stops after
the seconds, and when the controller goes. The controller has to go on talking dRuby (`touches` once a second,
as it does now), or the robot lets go of it after 15 s.

## What goes first

`picoruby-stackchan_logic/kernel/live.rb` decides, one packet of up to 480 bytes at a time:

1. Sound, the oldest first. When 14 (0.45 s) wait, the oldest is thrown away.
2. The rest of a picture that has begun.
3. The newest picture. One that waits is thrown away when a newer one is made.

So sound waits for one packet at most, not for a whole picture. A piece of sound is never cut in two: it waits until
all of it fits, and one larger than a packet is not kept.

## Sound

Once the viewer has answered REQUEST_OK to `sound`, the robot opens its microphone, and shows the same blue mark and lamp as for a
conversation. Each datagram is one object, 132 bytes for 32 ms, the same block that `hear_read` gives:

| At | Bytes | What |
|---|---|---|
| 0 | 2 | the sample before the first one, signed, lowest byte first |
| 2 | 1 | step index of IMA ADPCM, 0 to 88 |
| 3 | 1 | bit 0: speech, bit 1: the robot's own speaker sounds |
| 4 | 128 | 256 samples of 4 bits at 8 kHz, one channel, the lower half of a byte first |

- Each block can be decoded without the ones before it, so a lost one costs 32 ms. LOC says one object for each piece of sound; ADPCM is
  not in the registry it points to, so this form is our own decision.
- 32 ms was taken and not 64 ms: 132 bytes and all heads fit one packet of the radio (251 bytes) and 260 bytes need two, so the
  radio sends as many packets either way. It costs about 0.4 KB/s more in heads, and the sound is 32 ms younger.
- The time is that of the first sample, on the same clock as the pictures.
- A viewer who refuses `sound`, does not answer or leaves the track gets none, and the microphone stays off. When the track, the channel, the
  link or the picture ends, or the seconds are over, the task of the ear itself stops keeping sound within 32 ms, and the VM turns the chip and the mark off
  at its next round (50 ms).
- **A conversation and a viewer do not share the microphone.** If a conversation has it, the viewer's track ends with PUBLISH_DONE,
  status 0 (INTERNAL_ERROR), "the microphone is in use", and the pictures go on; it is tried again on the next channel. If a viewer has it, `hear_open`,
  `hear_stop`, `hear_probe` and `hear_record` answer `false`, and `hear_read` and `hear_tape` nothing. `live` says which: `sound:sending`,
  `asking`, `refused`, `busy`, `broken` or `off`.
- The echo canceller and the stopping of the robot's voice when someone speaks are off while a viewer listens, whatever the settings of the
  conversation are. So the robot's own voice is in the sound.

## What is said

The bytes are MOQT, from [picoruby-moqt](../picoruby-moqt/README.md), in the streams and datagrams of
[picoruby-sdu-streams](../picoruby-sdu-streams/README.md). The robot is MOQT's server and the original publisher.

| Stream | From | What |
|---|---|---|
| 3 | robot | SETUP; stays open |
| 2 | viewer | SETUP; stays open |
| 1 | both | PUBLISH of `sound` in `stackchan`/`live`, alias 1, priority 0; the viewer's REQUEST_OK or REQUEST_ERROR; PUBLISH_DONE |
| 5 | both | the same for `camera`, alias 2, priority 128, newest group first |
| 7, 11, 15, … | robot | one picture each: SUBGROUP_HEADER, one object, FIN |
| datagrams | robot | one piece of sound each |

- A picture is 2.7 to 5.3 KB. A QUIC datagram has to fit in one packet of about 1.2 KB, so pictures are streams, and
  sound of 132 bytes is a datagram.
- MOQT allows objects before REQUEST_OK. The robot waits for it and for the viewer's SETUP, so nothing is encoded for
  someone who does not want it.
- Groups are numbered as pictures are made. A number that never comes is a picture thrown away. The numbers go on
  from one viewer to the next and begin again when the robot restarts, so nobody may keep pictures by number across a restart.
- At the end the robot resets a picture it had begun, sends PUBLISH_DONE with the number of streams, and closes with
  code 0. If the line stands still, it closes the channel after about a second. What the viewer gets wrong closes it with MOQT's code.
- A viewer leaves one track by stopping or resetting its request stream. A STOP_SENDING for one picture is passed
  over, and REQUEST_UPDATE and every request from the viewer close the channel, as they are not implemented.

## Who may see

The dRuby link has no pairing: whoever connects can call the robot. The live channel asks for more:

1. `live_start` opens the door. Until then, and after the end, the channel is refused.
2. A viewer whose link is not yet paired is refused with "insufficient authentication", and the robot asks for pairing.
3. The robot shows a new random number of six digits on its screen, and the person enters it on the viewer's side.
4. The link is encrypted from then on, the dRuby bytes on it too, and the viewer opens the channel again.

Only LE Secure Connections with a number entered and a 16-byte key open the door. There are three numbers for each
`live_start`. The number is not printed, not in `live`, and not given over dRuby. Nothing is stored on the robot, so each new
connection asks again.

- `picoruby-ble` and the links of iPhone, Mac and Watch stay as they are: nothing they read or write asks for
  encryption, and NimBLE's settings change only between `live_start` and the end. The number comes in the callback of the
  connection, which this gem takes over for a link it asks to pair; it hands every other event on to `picoruby-ble`. That uses two functions of
  the fork's `ports/esp32/ble_common.h`, so a new fork may break the build here.
- **No robot, iPhone, Mac or Watch has tried it.** That they show the box for the number, that they do not remember the
  pairing and then fail to connect to a robot that has forgotten it, and that a Watch can enter a number are all open.
- Who has paired can see until the connection ends. Who only connects can still ask for a photo and the
  microphone over dRuby, but not while a viewer listens.

## The channel

The commands stay on dRuby and its GATT pair. An L2CAP channel was chosen over a second characteristic because
it says when the other side has no room (credits), and NimBLE throws a notification away without a word when
its buffers are gone. Nothing in picoruby or R2P2-ESP32 changes: the channel is made with NimBLE's own functions
beside `picoruby-ble`, which owns the host, and `build_config/nimble.sdkconfig` allows one channel.

- Not everything that is ready is handed to BLE at once, because what BLE holds is no longer passed by newer sound. The next SDU goes
  when at most `STACKCHAN_LIVE_PACKETS_AHEAD` (2) packets of 251 bytes wait in NimBLE and the controller together. An SDU of
  480 bytes is two, so about 1,000 bytes are ahead at most. **2 is a guess from the simulation, not measured on a robot.**
- NimBLE cuts an SDU when its buffers run out in the middle, and the channel then closes. Its 36 buffers are 12 of
  256 bytes and 24 of 320, and what L2CAP sends is only ever taken from the 12. With pieces of 97 bytes or more an SDU needs 5 at most: a piece takes
  one up to 223 bytes and one more for each 240 after that. So up to 12 - 5 = 7 may be in use, and 2 leaves room. The build fails if the
  numbers no longer fit, and a viewer that takes smaller pieces is refused. Answers over dRuby take from the same 12, and
  a burst of them just as an SDU is cut into pieces can still close the channel.
- Fewer ahead never cuts a packet, but the radio may run dry. If the controller frees its packets only once in each connection interval, 4
  packets are about 1,000 bytes an interval: 64 KB/s at 15 ms, 32 at 30 and 20 at 50.
- The count of the controller's packets is read from NimBLE's own `ble_hs_priv.h`, as no public function gives it. A new ESP-IDF may break the build here.
- Sending, closing and pairing run on NimBLE's host task, so a channel that ends cannot be freed while it is used.

## Numbers from a PC, not from the robot

The real encoder of esp32-camera makes 2,700 to 5,300 bytes of 160x120 at quality 40 from four photos. With
`test-host/live_test.rb`'s simulated line, a camera that makes 10 pictures a second, sound of 132 bytes each 32 ms, and nothing else on the line for 60 seconds:

| Line | Bytes a picture | Pictures a second | Age | Thrown away a second | Age of sound: mean, most | Sound thrown away |
|---|---|---|---|---|---|---|
| 5 KB/s | 4,000 | 0 | - | 9.9 | 137, 188 ms | 0 |
| 10 KB/s | 2,800 | 1.7 | 0.6 s | 8.2 | 67, 97 | 0 |
| | 4,000 | 1.2 | 0.9 | 8.7 | 67, 101 | 0 |
| | 5,300 | 0.9 | 1.1 | 9.0 | 66, 97 | 0 |
| 20 KB/s | 2,800 | 5.2 | 0.2 | 4.8 | 30, 55 | 0 |
| | 4,000 | 3.6 | 0.3 | 6.3 | 32, 55 | 0 |
| | 5,300 | 2.7 | 0.4 | 7.2 | 32, 55 | 0 |
| 40 KB/s | 4,000 | 7.7 | 0.2 | 2.2 | 18, 27 | 0 |

Sound takes all of a line of 5 KB/s, and on 10 KB/s about half. The same 10 and 20 KB/s with 4,000 bytes a picture, with other choices:

| | Pictures a second at 10, 20 KB/s | Mean age of sound at 10, 20 KB/s |
|---|---|---|
| As it is: 32 ms, 2 packets ahead | 1.2, 3.6 | 67, 32 ms |
| 10 packets ahead, 3 KB with the next SDU | 1.2, 3.6 | 223, 122 |
| 0 packets ahead | 0.7, 2.4 | 43, 26 |
| Sound of 64 ms, 260 bytes | 1.3, 3.7 | 82, 44, and 32 ms more in the making |
| No sound | 2.3, 4.7 | - |

The age of sound starts when a block is full, so 32 ms come on top. The ages leave out the time to take and encode a
picture and to read the microphone, which the simulation counts as nothing, and what encryption adds to each packet.

What the firmware for QEMU grew by:

| | Before this branch to now | Of that, the sound |
|---|---:|---:|
| Flash | 39,920 | 2,624 |
| Internal RAM, fixed | 1,952 | 176 |
| Internal RAM free after boot in QEMU, where BLE is not started | 3,208 less | 180 less |
| PSRAM, fixed | 92 | 0 |
| PSRAM, taken at the first `live_start` and kept | about 105,000 | 0 |

Of the last, 56,752 are three pictures and sixteen sounds, 38,400 the picture before encoding, 8,192 the task's
stack and about 2,000 the parts on their way. What NimBLE takes for an open channel and
for pairing is not in the table.
