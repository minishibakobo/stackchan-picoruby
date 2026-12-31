# picoruby-stackchan-live

An experiment: the robot's camera as a live picture over BLE. No robot has run it.

`live_start(seconds, quality)` over dRuby starts the camera at up to 10 pictures a second and answers the PSM
(0xD1) to open an L2CAP channel on; `live_stop` ends it, `live` answers the counts. The camera also stops after
the seconds, and when the controller goes. The controller has to go on talking dRuby (`touches` once a second,
as it does now), or the robot lets go of it after 15 s.

## What goes first

`picoruby-stackchan_logic/kernel/live.rb` decides, one part of 480 bytes at a time:

1. Sound, the oldest first. When 14 chunks wait, the oldest is thrown away.
2. The rest of a picture that has begun.
3. The newest picture. One that waits is thrown away when a newer one is made.

So sound waits for one part at most, not for a whole picture. No task makes sound chunks yet.

## The channel

Each L2CAP SDU is one byte of kind (1 sound, 2 picture), then the next bytes of that kind's stream of
[chunks](../picoruby-live-chunk/README.md). The receiver keeps one reader per kind.

The commands stay on dRuby and its GATT pair. An L2CAP channel was chosen over a second characteristic because
it says when the other side has no room (credits), and NimBLE throws a notification away without a word when
its buffers are gone. Nothing in picoruby or R2P2-ESP32 changes: the channel is made with NimBLE's own functions
beside `picoruby-ble`, which owns the host, and `build_config/nimble.sdkconfig` allows one channel.

- NimBLE cuts an SDU when its buffers run out in the middle, and the other side then loses its place. A part is
  only sent while no more than 12 of the 36 buffers are in use, and a send that fails closes the channel.
- Sending and closing run on NimBLE's host task, so a channel that ends cannot be freed while it is used.
- Anyone who can connect to the robot can open the channel, as anyone can ask for a photo now. The channel alone
  starts nothing.

## Numbers from a PC, not from the robot

The real encoder of esp32-camera makes 2,700 to 5,300 bytes of 160x120 at quality 40 from four photos. With
`test-host/live_test.rb`'s simulated line, a camera that makes 10 pictures a second, and nothing else on the line:

| Line | 2,800 bytes a picture | 4,000 | 5,300 |
|---|---|---|---|
| 5 KB/s | 1.7 a second, 1.1 s old | 1.2, 1.3 s | 0.9, 1.6 s |
| 10 KB/s | 3.5, 0.6 s | 2.4, 0.7 s | 1.8, 0.8 s |
| 20 KB/s | 7.0, 0.3 s | 4.9, 0.3 s | 3.7, 0.4 s |
| 40 KB/s | 10, 0.1 s | 9.8, 0.2 s | 7.4, 0.2 s |

The age leaves out the time to take and encode a picture, which the simulation counts as nothing.

What the firmware for QEMU grew by:

| | Bytes |
|---|---:|
| Flash | 20,528 |
| Internal RAM, fixed | 504 |
| Internal RAM free after boot in QEMU, where BLE is not started | 1,436 less |
| PSRAM, fixed | 84 |
| PSRAM, taken at the first `live_start` and kept | about 106,000 |

Of the last, 57,600 are three pictures and sixteen sounds, 38,400 the picture before encoding, 8,192 the task's
stack and about 2,000 the parts on their way. What NimBLE takes for an open channel is not in the table.
