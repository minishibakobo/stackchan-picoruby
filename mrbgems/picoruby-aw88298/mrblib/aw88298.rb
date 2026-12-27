class AW88298
  AW88298_ADDR = 0x36
  VOLUME_REG   = 0x0C
  AW_RATE_TBL  = [4, 5, 6, 8, 10, 11, 15, 20, 22, 44]

  def self.aw88298_reg06(sample_rate)
    rate = (sample_rate + 1102) / 2205
    idx = 0
    last = AW_RATE_TBL.length - 1
    idx += 1 while idx < last && rate > AW_RATE_TBL[idx]
    idx | 0x14C0
  end

  def self.volume_reg(db)
    unless (db.is_a?(Integer) || db.is_a?(Float)) && db <= 0 && db >= -96
      raise ArgumentError, "AW88298: volume_db must be from 0 to -96, got #{db.inspect}"
    end
    (-db * 2).to_i
  end

  def self.aw88298_init_writes(sample_rate, volume_db = 0)
    [[0x61, 0x0673], [0x04, 0x4040], [0x05, 0x0008],
     [0x06, aw88298_reg06(sample_rate)], [VOLUME_REG, (volume_reg(volume_db) << 8) | 0x64]].map do |reg, val|
      [reg, (val >> 8) & 0xFF, val & 0xFF]
    end
  end

  def initialize(i2c:, volume_db: 0)
    self.class.volume_reg(volume_db)
    @i2c = i2c
    @volume_db = volume_db
  end
  attr_reader :volume_db

  def init_amp(sample_rate)
    self.class.aw88298_init_writes(sample_rate, @volume_db).each do |reg, hi, lo|
      @i2c.write(AW88298_ADDR, reg, hi, lo)
    end
  end

  def volume_db=(db)
    @i2c.write(AW88298_ADDR, VOLUME_REG, self.class.volume_reg(db), 0x64)
    @volume_db = db
  end
end
