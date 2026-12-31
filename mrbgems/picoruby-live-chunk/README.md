# picoruby-live-chunk

An mrbgem for PicoRuby (mruby) that puts sound and pictures into a stream of bytes and takes them out again.
It knows no radio: the bytes may go over BLE, Wi-Fi or a file. It depends on no other gem, so another CoreS3
that only receives can take this directory alone.

```ruby
conf.gem gemdir: "path/to/picoruby-live-chunk"
```

```ruby
bytes = LiveChunk.pack(LiveChunk::PICTURE, number, time_ms, jpeg)

reader = LiveChunk::Reader.new(65_536)            # the longest body it keeps
reader.feed(bytes).each { |kind, number, time_ms, body| ... }
reader.missing(LiveChunk::PICTURE)                # numbers that never came
reader.late(LiveChunk::PICTURE)                   # came after a newer one, or twice, and were left out
reader.skipped                                    # bytes that were no chunk
```

C has the same in [`include/live_chunk.h`](include/live_chunk.h); it allocates nothing.

## The form, version 1

A chunk is 16 bytes, then the body. Numbers of more than one byte start with the lowest.

| At | Bytes | What |
|---|---|---|
| 0 | 2 | `LC` |
| 2 | 1 | version, 1 |
| 3 | 1 | kind: 1 sound, 2 picture |
| 4 | 4 | number, 0 to 0x7FFFFFFF, then 0 again; each kind counts for itself |
| 8 | 4 | time in ms by the sender's clock, 0 to 0x7FFFFFFF, then 0 again |
| 12 | 4 | length of the body in bytes |

- Every chunk that was made gets a number, also one the sender throws away. A gap says that something was
  not shown, not where it was lost.
- The form does not say what is in a body. Sender and receiver agree on that; StackChan sends JPEG.
- Cutting a chunk into small parts, and putting them in order again, is the carrier's work. The reader takes
  the bytes in pieces of any size.
- After bytes that are no chunk the reader goes on at the next `LC`. The form has no checksum: a carrier that
  can change bytes needs one of its own.
- A sender that starts again starts its numbers again, so take a new reader for each connection.
