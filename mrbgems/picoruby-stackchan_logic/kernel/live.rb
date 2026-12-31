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
    @froms = Array.new(slots, 0)
    @ends = Array.new(slots, 0)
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

  def fill(slot, from, upto)
    @states[slot] = WAITING
    @froms[slot] = from
    @ends[slot] = upto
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
    @at = @froms[@sending]
    true
  end

  def left = @ends[@sending] - @at

  def begun? = @sending != NONE && @at != @froms[@sending]

  def last_number = @made == 0 ? NONE : @number == 0 ? TOP : @number - 1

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
  SOUND       = 1
  PICTURE     = 2
  HELLO       = 3
  ASK_PICTURE = 5
  RESET       = 6
  END_SOUND   = 7
  END_PICTURE = 8
  GOODBYE     = 9
  HANG_UP     = 10

  GREETINGS = 3

  ASKED  = 0
  AGREED = 1
  OVER   = 2

  FIRST_PICTURE_STREAM = 7
  STREAMS_APART        = 4

  MOST_WAITS = 100

  PACKET_ROOM = 475

  SOUND_SLOTS    = 16
  SOUNDS_KEPT    = 14
  PICTURE_SLOTS  = 3
  PICTURES_KEPT  = 1

  attr_reader :quality, :count, :code, :cut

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
    @answers = Array.new(PICTURE + 1, ASKED)
    meet(false)
  end

  def open(quality)
    @quality = quality
    @on = true
  end

  def close
    return unless @on
    @wipe = true
    @on = false
    @ending = @link != 0
    @waits = 0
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
    meet(link != 0 && !@on)
  end

  def hear_setup
    @setup = true
  end

  def answer(kind, agreed)
    return if agreed && @answers[kind] != ASKED
    @answers[kind] = agreed ? AGREED : OVER
    return if agreed
    kind == PICTURE ? drop_pictures : @sounds.clear
  end

  def refuse_sound(reason)
    @refused = reason if @refused == 0
    @sounds.clear
  end

  attr_reader :refused

  def answered?(kind) = @answers[kind] != ASKED

  def fail(code)
    @code = code
    @ending = true
  end

  def wants?(kind) = @on && !@ending && @link != 0 && (kind == SOUND || kind == PICTURE) && @setup && @answers[kind] == AGREED &&
                      (kind == PICTURE || @refused == 0)

  def slot(kind)
    return StackchanLiveShelf::NONE unless wants?(kind)
    @taken[kind] = @stops
    shelf(kind).slot
  end

  def number(kind) = shelf(kind).number
  def last_number(kind) = shelf(kind).last_number
  def streams(kind) = kind == PICTURE ? @streams : 0
  def picture_stream = FIRST_PICTURE_STREAM + STREAMS_APART * (@streams - 1)

  def fill(kind, slot, from, upto)
    return false if !wants?(kind) || @taken[kind] != @stops
    if upto == 0 || (kind == SOUND && upto - from > PACKET_ROOM)
      @failed += 1
      return true
    end
    shelf(kind).fill(slot, from, upto)
    true
  end

  def waiting? = @link != 0 && (@ending || @greeted < GREETINGS || (@refused != 0 && @answers[SOUND] == AGREED) || @sounds.anything? || @pictures.anything?)

  def turn(room)
    @turn = due
    return @turn if @turn == 0 || @turn > PICTURE
    left = shelf(@turn).left
    return @turn = 0 if @turn == SOUND && left > room
    @count = room < left ? room : left
    @turn
  end

  def sending = shelf(@turn).sending
  def at = shelf(@turn).at
  def last? = shelf(@turn).left == @count

  def sent
    @waits = 0
    case @turn
    when SOUND, PICTURE
      shelf(@turn).advance(@count)
      @bytes = @bytes > 1_000_000_000 ? @count : @bytes + @count
    when RESET then @cut = 0
    when END_SOUND then @answers[SOUND] = OVER
    when END_PICTURE then @answers[PICTURE] = OVER
    when GOODBYE then @bye = true
    else @greeted += 1
    end
  end

  def late?
    return false if !@ending || @link == 0
    @waits += 1
    @waits > MOST_WAITS
  end

  def report
    "#{state},sound:#{sound_state},links:#{@links},pictures:#{@pictures.made},sent:#{@pictures.sent}," \
      "dropped:#{@pictures.dropped},failed:#{@failed},sounds:#{@sounds.made},sounds_sent:#{@sounds.sent},sounds_dropped:#{@sounds.dropped},bytes:#{@bytes}"
  end

  private

  def meet(ending)
    @ending = ending
    @greeted = 0
    @setup = false
    @answers[SOUND] = ASKED
    @answers[PICTURE] = ASKED
    @streams = 0
    @cut = 0
    @code = 0
    @refused = 0
    @bye = false
    @waits = 0
  end

  def state
    return "off" unless @on
    return "waiting" if @link == 0
    return "ending" if @ending
    return "asking" if !@setup || @answers[PICTURE] == ASKED
    @answers[PICTURE] == AGREED ? "sending" : "refused"
  end

  def sound_state
    return "off" if !@on || @link == 0
    return "busy" if @refused == 1
    return "broken" if @refused != 0
    return "asking" if !@setup || @answers[SOUND] == ASKED
    @answers[SOUND] == AGREED ? "sending" : "refused"
  end

  def due
    return 0 if @link == 0
    return HANG_UP if @bye
    return GOODBYE if @code != 0 || (@ending && @greeted < GREETINGS)
    return HELLO + @greeted if @greeted < GREETINGS
    return RESET if @cut != 0
    return END_SOUND if @refused != 0 && @answers[SOUND] == AGREED
    return media unless @ending
    return END_SOUND if @answers[SOUND] == AGREED
    return END_PICTURE if @answers[PICTURE] == AGREED
    GOODBYE
  end

  def media
    return SOUND if @sounds.next?
    fresh = @pictures.sending == StackchanLiveShelf::NONE
    return 0 unless @pictures.next?
    @streams += 1 if fresh
    PICTURE
  end

  def shelf(kind) = kind == SOUND ? @sounds : @pictures

  def drop_pictures
    @cut = picture_stream if @pictures.begun?
    @streams -= 1 if @pictures.sending != StackchanLiveShelf::NONE && !@pictures.begun?
    @pictures.clear
  end

  def clear
    @sounds.clear
    drop_pictures
  end
end
