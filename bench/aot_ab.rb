# Interpreted Ruby vs the AOT kernels, on the VM `bin/picorake aot:host` builds:
#
#   cat mrbgems/picoruby-aw88298/mrblib/aw88298.rb bench/aot_ab.rb > build/aot_ab.rb
#   build/host-aot/bin/picoruby build/aot_ab.rb
#
# Each pair is checked for equal bytes before it is timed. Microseconds per call.

def ulaw_decode_rb(src)
  out = "\0" * (src.bytesize * 2)
  i = 0
  while i < src.bytesize
    u = (~src.getbyte(i)) & 0xFF
    t = (((u & 0x0F) << 3) + 0x84) << ((u & 0x70) >> 4)
    v = ((u & 0x80) != 0 ? (0x84 - t) : (t - 0x84)) & 0xFFFF
    out.setbyte(i * 2, v & 0xFF)
    out.setbyte(i * 2 + 1, v >> 8)
    i += 1
  end
  out
end

# ILI9342#blit_glyph without the kernel: an Array of bytes per row.
def glyph_rb(w, rows, fg, bg)
  out = []
  y = 0
  while y < rows.size
    bytes = []
    bit = w - 1
    while bit >= 0
      c = ((rows[y] >> bit) & 1) == 1 ? fg : bg
      bytes << ((c >> 8) & 0xFF) << (c & 0xFF)
      bit -= 1
    end
    out << bytes
    y += 1
  end
  out
end

class Sink
  attr_reader :out
  def initialize; @out = ""; end
  def write(s); @out << s; end
end

def time_us(reps)
  t0 = Time.now.to_f
  reps.times { yield }
  ((Time.now.to_f - t0) * 1_000_000 / reps).round(1)
end

def report(label, a, b)
  puts "#{label}\tinterpreted #{a}\tAOT #{b}"
end

src = "\0" * 4096
i = 0
while i < src.bytesize
  src.setbyte(i, (i * 37) % 256)
  i += 1
end
raise "ulaw_decode differs" unless StackchanAot.ulaw_decode(src) == ulaw_decode_rb(src)
report("ulaw_decode 4096 B", time_us(20) { ulaw_decode_rb(src) }, time_us(200) { StackchanAot.ulaw_decode(src) })

sink = Sink.new
AW88298.new(i2c: nil, i2s: sink).play_ulaw(src * 4)
decoded = ulaw_decode_rb(src * 4)
raise "play_ulaw differs" unless sink.out.byteslice(0, decoded.bytesize) == decoded
spk = AW88298.new(i2c: nil, i2s: Sink.new)
report("play_ulaw 16384 B (core 1)", time_us(5) { ulaw_decode_rb(src * 4) }, time_us(20) { spk.play_ulaw(src * 4) })

rows = []
16.times { |y| rows << ((y * 40503 + 12345) & 0xFFFF) }
flat = glyph_rb(16, rows, 0xFFFF, 0).flatten.pack("C*")
raise "glyph16 differs" unless StackchanAot.glyph16(16, 0xFFFF, 0, *rows) == flat
report("glyph 16x16", time_us(400) { glyph_rb(16, rows, 0xFFFF, 0) }, time_us(400) { StackchanAot.glyph16(16, 0xFFFF, 0, *rows) })

def motion_rb(prev, now, threshold)
  n = now.bytesize
  return 0 if n == 0 || prev.bytesize != n
  diffs = []
  shift = 0
  n.times { |i| shift += now.getbyte(i) - prev.getbyte(i) }
  shift /= n
  n.times { |i| diffs << i if (now.getbyte(i) - prev.getbyte(i) - shift).abs > threshold }
  return 0 if diffs.empty?
  amount = diffs.size
  xs = 0
  ys = 0
  diffs.each do |i|
    xs += i % 40
    ys += i / 40
  end
  amount * 65536 + (xs / amount) * 256 + ys / amount
end

def picture(seed, lift)
  s = "\0" * 1200
  i = 0
  while i < 1200
    s.setbyte(i, (i * seed + lift) % 200)
    i += 1
  end
  s
end

still = picture(37, 40)
[[still, still], [still, picture(37, 60)], [still, picture(37, 20)], [still, picture(53, 40)],
 [picture(53, 90), still], [still, "\0" * 1199], ["", ""]].each do |a, b|
  [0, 25, 255].each do |t|
    raise "motion differs" unless StackchanAot.motion(a, b, t) == motion_rb(a, b, t)
  end
end
other = picture(53, 40)
report("motion 40x30", time_us(200) { motion_rb(still, other, 25) }, time_us(400) { StackchanAot.motion(still, other, 25) })
