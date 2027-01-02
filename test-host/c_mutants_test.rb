require 'test/unit'
require 'c_mutants'

class CMutantsTest < Test::Unit::TestCase
  def changes(source)
    CMutants.find(source).map { |m| [m[:line], m[:before], m[:after]] }
  end

  def in_a_function(body) = changes("int f(int a, int b[]) {\n#{body}\n}\n")

  def test_an_operator_between_two_values_is_swapped
    assert_equal [[2, 'a + 1 >= 3', '!(a + 1 >= 3)'], [2, '+', '-'], [2, '1', '2'], [2, '>=', '>'], [2, '3', '4'], [3, '0', '1']],
                 in_a_function("if (a + 1 >= 3) return\n0;")
    assert_equal [[2, '&&', '||']], in_a_function('return a && a;')
    assert_equal [[2, 'a += a;', ';'], [2, '+=', '-=']], in_a_function('a += a;')
  end

  def test_a_sign_before_a_value_stays
    assert_equal [], in_a_function('return -a;')
    assert_equal [], in_a_function('return *b;')
    assert_equal [[2, 'f(a, &a);', ';']], in_a_function('f(a, &a);')
    assert_equal [[2, 'f(a++, b->c);', ';']], in_a_function('f(a++, b->c);')
  end

  def test_each_condition_of_a_chain_is_negated
    wanted = [[2, 'a > a', '!(a > a)'], [2, '>', '>='], [2, 'a < a', '!(a < a)'], [2, '<', '<=']]
    assert_equal wanted, in_a_function('return a > a ? a : a < a ? a : a;')
    assert_equal [[2, '(a)', '!((a))']], in_a_function('return f((a) ? a : a, b);')
  end

  def test_a_statement_goes_but_the_head_of_a_loop_stays
    assert_equal ['f(a, b);'], in_a_function("for (; a; a++) f(a,\n b);").map { |_, before, _| before.tr("\n", '') }
    assert_equal [[2, 'a', '!(a)'], [2, 'f(a, b);', ';'], [3, 'f(b, a);', ';']], in_a_function("if (a) f(a, b);\nelse f(b, a);")
  end

  def test_words_numbers_and_what_is_no_code
    assert_equal [[2, '0x3Fu', '64u']], in_a_function('return 0x3Fu;')
    assert_equal [], in_a_function('return 1.5f;')
    assert_equal [[2, 'true', 'false']], in_a_function('return true;')
    assert_equal [], in_a_function("return \"a + 1\" /* 1 + 1 */; // 1 + 1")
    assert_equal [[3, '2', '3'], [3, '*', '/'], [3, '4', '5']], changes("#include <a-1.h>\n#if A > 1\n#define B(x) (2 * 4)\n#endif\n")
  end

  def test_the_offset_is_in_bytes_and_the_change_fits_there
    source = "const char a[] = \"顔\";\nint b = 1;\n"
    mutant = CMutants.find(source).first
    assert_equal '1', source.byteslice(mutant[:offset], 1)
    assert_equal 2, mutant[:line]
  end
end
