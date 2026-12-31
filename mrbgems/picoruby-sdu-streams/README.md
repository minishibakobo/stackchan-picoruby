# picoruby-sdu-streams

An mrbgem for PicoRuby (mruby), not a RubyGem for CRuby: streams and datagrams, as QUIC has them, over one channel that
carries packets whole and in order, such as a BLE L2CAP channel. MOQT needs both and L2CAP has neither.
**No draft defines this. It is our own form, and only two sides that both use it can talk.** It knows nothing of MOQT
and depends on no other gem.

## The form

Each packet (an L2CAP SDU) is one of these. Its end is the end of the packet, so no length is sent. Numbers are 4 bytes,
the highest first, and at most 2^31-1.

| First byte | Then | What it is in QUIC |
|---|---|---|
| 0 | the datagram, whole | DATAGRAM |
| 1 | stream, bytes | STREAM |
| 2 | stream, bytes, which may be none | STREAM with FIN |
| 3 | stream, error code | RESET_STREAM |
| 4 | stream, error code | STOP_SENDING |
| 5 | error code | CONNECTION_CLOSE; the sender then closes the channel |

- Streams are numbered as in QUIC: from 0, 1, 2 and 3 in steps of 4. 0 is a stream of both directions opened by the
  side that opened the channel, 1 one opened by the other side, 2 and 3 the same for streams of one direction.
- The bytes of one stream arrive in order, and packets of different streams may be mixed. Nothing is sent again or
  numbered, because the channel already does that.
- There is no flow control for each stream, only the channel's own. A sender decides the order.
- Any other first byte, or a packet too short or too long, ends the channel.

## For the camera of StackChan

L2CAP has no ALPN, so the PSM 0xD1 means this form with MOQT draft 23 in it. The robot sends packets of up to 480 bytes
and takes up to 128; the other side has to accept 480. A change of either draft or form needs another PSM.

```ruby
SduStreams.stream(7, bytes, true)           # also datagram(bytes), reset(stream, code), stop(stream, code), close(code)
SduStreams.unpack(packet)                   # [kind, stream, bytes or code], or nil
```
