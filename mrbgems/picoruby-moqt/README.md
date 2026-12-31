# picoruby-moqt

An mrbgem for PicoRuby (mruby), not a RubyGem for CRuby: a small part of MOQT
([draft-ietf-moq-transport-23](https://datatracker.ietf.org/doc/draft-ietf-moq-transport/23/)) and the time of LOC
([draft-ietf-moq-loc-05](https://datatracker.ietf.org/doc/draft-ietf-moq-loc/05/)), as bytes. It opens no connection
and knows no radio, so the same bytes can go over BLE, Wi-Fi or a file. It depends on no other gem, so another CoreS3
can take this directory alone, to send or to receive.

```ruby
conf.gem gemdir: "path/to/picoruby-moqt"
```

```ruby
MOQT.setup("my-robot")                                      # the first message on each side's control stream
MOQT.publish(3, ["stackchan", "live"], "camera", 2, 1000, 128, MOQT::DESCENDING)   # on a new bidirectional stream
MOQT.subgroup(2, number, time_ms, jpeg)                     # a whole unidirectional stream: one object, then FIN
MOQT.datagram(1, number, time_ms, sound)                    # one datagram
MOQT.publish_done(2, streams, "")                           # the last message on the PUBLISH stream, then FIN
MOQT.request_ok                                             # what the receiver answers
MOQT.request_error(0x20, 0, "no")

control = MOQT::Control.new                                 # one for each control or request stream
control.feed(bytes).each { |type, *fields| ... }
picture = MOQT::Subgroup.new(65_536)                        # one for each stream of objects
picture.feed(bytes).each { |track, group, object, time, status, body| ... }
picture.finish                                              # at FIN: raises if an object is torn
MOQT.read_datagram(bytes)                                   # the same six fields
```

What breaks a rule raises `MOQT::Error` with the draft's error code. C has the same and a little more in
[`include/moqt.h`](include/moqt.h); it allocates nothing.

## What is here

| | Written | Read |
|---|---|---|
| vi64, all nine lengths | yes | yes, the long forms too |
| SETUP | with MOQT_IMPLEMENTATION | the same; other options are passed over |
| PUBLISH | LARGEST_OBJECT; TIMESCALE, DEFAULT_PUBLISHER_PRIORITY, DEFAULT_PUBLISHER_GROUP_ORDER | the same; the other parameters are checked and dropped, but LOCATION_FILTER and FILL_PARAMETERS are refused as not implemented |
| REQUEST_OK | without parameters | as an answer to PUBLISH: EXPIRES is allowed and dropped |
| REQUEST_ERROR | without details | details are passed over |
| PUBLISH_DONE | yes | yes |
| OBJECT_DATAGRAM | yes | every Type Flags value |
| SUBGROUP_HEADER and its objects | with Subgroup ID 0 or a given one | every Type Flags value |
| Object properties | LOC Timestamp and Timescale | the same; others are passed over, one that has to be understood is refused |

PUBLISH was taken before SUBSCRIBE because the side with the camera is also the side with the least memory: it says
what it has and has only a yes or no to read.

Not here: SUBSCRIBE and SUBSCRIBE_OK, REQUEST_UPDATE, PUBLISH_STATE_NOTIFY, FETCH, TRACK_STATUS, the namespace messages,
GOAWAY, authorization tokens, padding, and anything about when to send. This gem alone is not an MOQT endpoint.

In Ruby a number has to fit the VM's integer, which is 31 bits on the robot; a larger one that arrives raises
`RangeError`. C has all 64 bits.

## A picture as an object: our own decision

Neither draft says how to carry JPEG, and the WebCodecs registry that LOC points to has no JPEG. So this is ours:

- One picture is one whole JPEG file, from FF D8 to FF D9, as the payload of one object.
- Each picture is a group of its own with one object, number 0, in subgroup 0. Each can be shown without another.
- A receiver knows it is JPEG from the track's name. No CODEC_STRING is sent, as there is no registered one to send.
- The time is LOC's Timestamp with a Timescale of 1000 on the track, so in milliseconds, from the sender's start and
  not from 1970.

## Checked against

`test-host/moqt_test.rb` compares every byte with what the low-level writers of
[moqt-js](https://github.com/shiguredo/moqt-js) (Apache-2.0) made at commit `d5393cb735a2f6236ffd87ac107d1c94d0b85762`,
and reads those bytes back cut at different places. `test-host/fixtures/moqt_vectors.mjs` made
`moqt_vectors.txt` from moqt-js compiled to CommonJS; `[256]` there stands for 256 bytes of 5a. No code of moqt-js is
copied. It has not talked to another MOQT implementation.
