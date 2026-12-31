# picoruby-stackchan-live

An experiment: the robot's camera as a live picture over BLE. No robot has run it.

`live_start(seconds, quality)` over dRuby starts the camera at up to 10 pictures a second and answers the PSM
(0xD1) to open an L2CAP channel on, once the number on the robot's screen has been entered; `live_stop` ends it, `live` answers the counts. The camera also stops after
the seconds, and when the controller goes. The controller has to go on talking dRuby (`touches` once a second,
as it does now), or the robot lets go of it after 15 s.

## What goes first

`picoruby-stackchan_logic/kernel/live.rb` decides, one packet of up to 480 bytes at a time:

1. Sound, the oldest first. When 14 wait, the oldest is thrown away.
2. The rest of a picture that has begun.
3. The newest picture. One that waits is thrown away when a newer one is made.

So sound waits for one packet at most, not for a whole picture. No task makes sound yet.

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
  sound of 256 bytes is a datagram.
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
  microphone over dRuby.

## The channel

The commands stay on dRuby and its GATT pair. An L2CAP channel was chosen over a second characteristic because
it says when the other side has no room (credits), and NimBLE throws a notification away without a word when
its buffers are gone. Nothing in picoruby or R2P2-ESP32 changes: the channel is made with NimBLE's own functions
beside `picoruby-ble`, which owns the host, and `build_config/nimble.sdkconfig` allows one channel.

- NimBLE cuts an SDU when its buffers run out in the middle, and the other side then loses its place. A packet is
  only sent while no more than 12 of the 36 buffers are in use, and a send that fails closes the channel.
- Sending, closing and pairing run on NimBLE's host task, so a channel that ends cannot be freed while it is used.

## Numbers from a PC, not from the robot

The real encoder of esp32-camera makes 2,700 to 5,300 bytes of 160x120 at quality 40 from four photos. With
`test-host/live_test.rb`'s simulated line, a camera that makes 10 pictures a second, and nothing else on the line:

| Line | 2,800 bytes a picture | 4,000 | 5,300 |
|---|---|---|---|
| 5 KB/s | 1.7 a second, 1.1 s old | 1.2, 1.3 s | 0.9, 1.6 s |
| 10 KB/s | 3.5, 0.6 s | 2.4, 0.7 s | 1.8, 0.8 s |
| 20 KB/s | 7.0, 0.3 s | 4.9, 0.3 s | 3.7, 0.4 s |
| 40 KB/s | 10, 0.1 s | 9.8, 0.2 s | 7.4, 0.2 s |

The age leaves out the time to take and encode a picture, which the simulation counts as nothing, and what
encryption adds to each packet.

What the firmware for QEMU grew by:

| | Bytes |
|---|---:|
| Flash | 37,296 |
| Internal RAM, fixed | 1,776 |
| Internal RAM free after boot in QEMU, where BLE is not started | 3,028 less |
| PSRAM, fixed | 92 |
| PSRAM, taken at the first `live_start` and kept | about 105,000 |

Of the last, 56,752 are three pictures and sixteen sounds, 38,400 the picture before encoding, 8,192 the task's
stack and about 2,000 the parts on their way. What NimBLE takes for an open channel and
for pairing is not in the table.
