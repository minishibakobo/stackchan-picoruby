class FT6336
  ADDR         = 0x38
  REG_STATUS   = 0x02
  REPORT_BYTES = 6
  MAX_FINGERS  = 2

  def initialize(i2c)
    @i2c     = i2c
    @touched = false
  end

  def read
    report  = @i2c.read(ADDR, REPORT_BYTES, REG_STATUS)
    fingers = report.getbyte(0) & 0x0F
    return nil if fingers == 0 || fingers > MAX_FINGERS
    [((report.getbyte(1) & 0x0F) << 8) | report.getbyte(2),
     ((report.getbyte(3) & 0x0F) << 8) | report.getbyte(4)]
  end

  def poll
    point = read
    began = !point.nil? && !@touched
    @touched = !point.nil?
    began ? point : nil
  end
end
