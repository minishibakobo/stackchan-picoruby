class CMutants
  SWAPS = {
    ">=" => ">", ">" => ">=", "<=" => "<", "<" => "<=", "==" => "!=", "!=" => "==",
    "+" => "-", "-" => "+", "*" => "/", "/" => "*", "%" => "*",
    "<<" => ">>", ">>" => "<<", "|" => "&", "&" => "|", "&&" => "||", "||" => "&&",
    "+=" => "-=", "-=" => "+="
  }.freeze
  TOKEN = %r{
    (?<skip>\s+|//[^\n]*|/\*.*?\*/|^[ ]*\#[ ]*define[ ]+\w+(\([^)]*\))?|^[ ]*\#(\\\n|[^\n])*)
    |(?<text>"(\\.|[^"\\])*"|'(\\.|[^'\\])*')
    |(?<number>0[xX]\h+[uUlL]*|\d+[uUlL]*(?![\w.])|[\d.]*\d[\w.]*)
    |(?<word>[A-Za-z_]\w*)
    |(?<sign><<=|>>=|\.\.\.|->|\+\+|--|[-+*/%&|^<>=!]=|<<|>>|&&|\|\||.)
  }mx
  WORDS_BEFORE_A_SIGN = %w[return case sizeof else].freeze
  NOT_A_STATEMENT = %w[if else for while do switch case default return goto break continue static const typedef struct enum union extern].freeze
  OPENERS = ["(", "["].freeze
  CLOSERS = [")", "]"].freeze
  ENDS_BEFORE_A_CONDITION = [*OPENERS, "{", "}", ";", ",", "=", "+=", "-=", "?", ":", "return"].freeze
  Token = Struct.new(:kind, :text, :at)

  def self.find(source) = new(source).find

  def initialize(source)
    @source = source
    @tokens = []
    at = 0
    while (found = TOKEN.match(source, at))
      kind = %i[skip text number word sign].find { |name| found[name] }
      @tokens << Token.new(kind, found[0], at) unless kind == :skip
      at = found.end(0)
    end
    @mutants = []
  end

  def find
    @tokens.each_with_index do |token, i|
      case token.kind
      when :number then number(token)
      when :word then word(token, i)
      when :sign then sign(token, i)
      end
    end
    statements
    @mutants.uniq.sort_by { |mutant| mutant[:offset] }
  end

  private

  def number(token)
    digits, suffix = token.text.match(/\A(0[xX]\h+|\d+)([uUlL]*)\z/)&.captures
    add(token.at, token.text, "#{Integer(digits) + 1}#{suffix}") if digits
  end

  def word(token, i)
    add(token.at, token.text, token.text == "true" ? "false" : "true") if %w[true false].include?(token.text)
    return unless %w[if while].include?(token.text) && @tokens[i + 1]&.text == "("
    last = closing(i + 1)
    negate(i + 2, last - 1)
  end

  def sign(token, i)
    return negate(condition_start(i), i - 1) if token.text == "?"
    add(token.at, token.text, SWAPS[token.text]) if SWAPS.key?(token.text) && between_values?(i)
  end

  def between_values?(i)
    before = @tokens[i - 1]
    return false if i.zero? || WORDS_BEFORE_A_SIGN.include?(before.text)
    before.kind != :sign || CLOSERS.include?(before.text)
  end

  def closing(i)
    depth = 0
    i.upto(@tokens.size - 1) do |at|
      depth += 1 if @tokens[at].text == "("
      depth -= 1 if @tokens[at].text == ")"
      return at if depth.zero?
    end
    raise ArgumentError, "a parenthesis does not close at byte #{@tokens[i].at}"
  end

  def condition_start(i)
    depth = 0
    (i - 1).downto(0) do |at|
      text = @tokens[at].text
      return at + 1 if depth.zero? && ENDS_BEFORE_A_CONDITION.include?(text)
      depth += 1 if CLOSERS.include?(text)
      depth -= 1 if OPENERS.include?(text)
    end
    0
  end

  def negate(from, to)
    text = slice(from, to)
    add(@tokens[from].at, text, "!(#{text})")
  end

  def statements
    depth = 0
    parentheses = 0
    starts = false
    @tokens.each_with_index do |token, i|
      statement(i) if starts && depth.positive? && parentheses.zero? && token.kind == :word && !NOT_A_STATEMENT.include?(token.text)
      depth += { "{" => 1, "}" => -1 }.fetch(token.text, 0)
      parentheses += { "(" => 1, ")" => -1 }.fetch(token.text, 0)
      starts = %w[; { } else].include?(token.text) || (token.text == ")" && head?(i))
    end
  end

  def head?(i)
    depth = 0
    i.downto(1) do |at|
      depth += { ")" => 1, "(" => -1 }.fetch(@tokens[at].text, 0)
      return %w[if for while].include?(@tokens[at - 1].text) if depth.zero?
    end
    false
  end

  def statement(i)
    depth = 0
    i.upto(@tokens.size - 1) do |at|
      depth += { "(" => 1, "{" => 1, ")" => -1, "}" => -1 }.fetch(@tokens[at].text, 0)
      return if depth.negative?
      return add(@tokens[i].at, slice(i, at), ";") if depth.zero? && @tokens[at].text == ";"
    end
  end

  def slice(from, to) = @source[@tokens[from].at...(@tokens[to].at + @tokens[to].text.size)]

  def add(at, before, after)
    @mutants << { line: @source[0, at].count("\n") + 1, offset: @source[0, at].bytesize, before: before, after: after }
  end
end
