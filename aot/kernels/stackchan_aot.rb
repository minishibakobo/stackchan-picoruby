module StackchanAot
  #: (Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer) -> String
  def self.glyph16(w, fg, bg, r0, r1, r2, r3, r4, r5, r6, r7, r8, r9, r10, r11, r12, r13, r14, r15)
    rows = [r0, r1, r2, r3, r4, r5, r6, r7, r8, r9, r10, r11, r12, r13, r14, r15]
    out = "\0".b * (w * 32)
    j = 0
    y = 0
    while y < 16
      bit = w - 1
      while bit >= 0
        c = ((rows[y] >> bit) & 1) == 1 ? fg : bg
        out.setbyte(j, (c >> 8) & 0xFF)
        out.setbyte(j + 1, c & 0xFF)
        j += 2
        bit -= 1
      end
      y += 1
    end
    out
  end
end
