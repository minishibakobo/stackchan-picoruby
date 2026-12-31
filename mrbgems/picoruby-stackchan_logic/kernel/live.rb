class StackchanLiveShelf
  FREE    = 0
  FILLING = 1
  WAITING = 2
  SENDING = 3

  TOP  = 0x7FFFFFFF
  NONE = -1

  attr_reader :number, :sending, :at, :made, :sent, :dropped

  def initialize(slots, kept)
    @kept = kept
    @slots = slots
    @states = Array.new(slots, FREE)
    @sizes = Array.new(slots, 0)
    @ages = Array.new(slots, 0)
    @age = 0
    @number = 0
    @waiting = 0
    @sending = NONE
    @at = 0
    @made = 0
    @sent = 0
    @dropped = 0
  end

  def slot
    free = find(FILLING)
    free = find(FREE) if free == NONE
    @states[free] = FILLING if free != NONE
    free
  end

  def fill(slot, size)
    @states[slot] = WAITING
    @sizes[slot] = size
    @ages[slot] = @age
    @age = after(@age)
    @number = after(@number)
    @waiting += 1
    @made += 1
    return if @waiting <= @kept
    @states[oldest] = FREE
    @waiting -= 1
    @dropped += 1
  end

  def next?
    return true if @sending != NONE
    return false if @waiting == 0
    @sending = oldest
    @states[@sending] = SENDING
    @waiting -= 1
    @at = 0
    true
  end

  def left = @sizes[@sending] - @at

  def advance(bytes)
    @at += bytes
    return if left > 0
    @states[@sending] = FREE
    @sending = NONE
    @sent += 1
  end

  def clear
    @dropped += @waiting
    @dropped += 1 if @sending != NONE
    i = 0
    while i < @slots
      @states[i] = FREE if @states[i] != FILLING
      i += 1
    end
    @waiting = 0
    @sending = NONE
  end

  def anything? = @sending != NONE || @waiting > 0

  private

  def after(count) = count == TOP ? 0 : count + 1

  def find(state)
    i = 0
    while i < @slots
      return i if @states[i] == state
      i += 1
    end
    NONE
  end

  def oldest
    found = NONE
    i = 0
    while i < @slots
      found = i if @states[i] == WAITING && (found == NONE || @ages[i] < @ages[found])
      i += 1
    end
    found
  end
end

class StackchanLiveLogic
  SOUND   = 1
  PICTURE = 2

  SOUND_SLOTS    = 16
  SOUNDS_KEPT    = 14
  PICTURE_SLOTS  = 3
  PICTURES_KEPT  = 1

  attr_reader :quality, :count

  def initialize
    @sounds = StackchanLiveShelf.new(SOUND_SLOTS, SOUNDS_KEPT)
    @pictures = StackchanLiveShelf.new(PICTURE_SLOTS, PICTURES_KEPT)
    @on = false
    @wipe = false
    @quality = 0
    @link = 0
    @links = 0
    @turn = 0
    @count = 0
    @bytes = 0
    @failed = 0
    @stops = 0
    @taken = Array.new(PICTURE + 1, 0)
  end

  def open(quality)
    @quality = quality
    @on = true
  end

  def close
    return unless @on
    @wipe = true
    @on = false
    @stops = @stops == StackchanLiveShelf::TOP ? 0 : @stops + 1
  end

  def wipe?
    wipe = @wipe
    @wipe = false
    clear if wipe
    wipe
  end

  def linked(link)
    return if link == @link
    @link = link
    @links += 1 if link != 0
    clear
  end

  def wants?(kind) = @on && @link != 0 && (kind == SOUND || kind == PICTURE)

  def slot(kind)
    return StackchanLiveShelf::NONE unless wants?(kind)
    @taken[kind] = @stops
    shelf(kind).slot
  end

  def number(kind) = shelf(kind).number

  def fill(kind, slot, size)
    return false if !wants?(kind) || @taken[kind] != @stops
    if size == 0
      @failed += 1
      return true
    end
    shelf(kind).fill(slot, size)
    true
  end

  def waiting? = @sounds.anything? || @pictures.anything?

  def turn(room)
    @turn = @sounds.next? ? SOUND : @pictures.next? ? PICTURE : 0
    return 0 if @turn == 0
    left = shelf(@turn).left
    @count = room < left ? room : left
    @turn
  end

  def sending = shelf(@turn).sending
  def at = shelf(@turn).at

  def sent
    shelf(@turn).advance(@count)
    @bytes = @bytes > 1_000_000_000 ? @count : @bytes + @count
  end

  def report
    "#{@on ? @link == 0 ? 'waiting' : 'sending' : 'off'},links:#{@links},pictures:#{@pictures.made},sent:#{@pictures.sent}," \
      "dropped:#{@pictures.dropped},failed:#{@failed},sounds:#{@sounds.made},sounds_sent:#{@sounds.sent},sounds_dropped:#{@sounds.dropped},bytes:#{@bytes}"
  end

  private

  def shelf(kind) = kind == SOUND ? @sounds : @pictures

  def clear
    @sounds.clear
    @pictures.clear
  end
end
