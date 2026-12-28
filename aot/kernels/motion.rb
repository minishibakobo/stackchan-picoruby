module StackchanAot
  #: (String, String, Integer) -> Integer
  def self.motion(prev, now, threshold)
    n = now.bytesize
    return 0 if n == 0 || prev.bytesize != n
    shift = 0
    i = 0
    while i < n
      shift += now.getbyte(i) - prev.getbyte(i)
      i += 1
    end
    shift /= n
    amount = 0
    xs = 0
    ys = 0
    i = 0
    while i < n
      d = now.getbyte(i) - prev.getbyte(i) - shift
      d = -d if d < 0
      if d > threshold
        amount += 1
        xs += i % 40
        ys += i / 40
      end
      i += 1
    end
    return 0 if amount == 0
    amount * 65536 + (xs / amount) * 256 + ys / amount
  end
end
