require 'test/unit'
require 'open3'
require 'prism'
require 'stringio'

class SourceRulesTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  GIT = ['git', '-c', "safe.directory=#{ROOT}", '-C', ROOT]
  TRACKED = IO.popen([*GIT, 'ls-files'], &:read).lines(chomp: true).select { |f| File.file?(File.join(ROOT, f)) }
  raise 'git lists no file of this repository' if TRACKED.empty?
  RUBY = TRACKED.grep(/\.(rb|rake)\z|(\A|\/)(Rakefile|Gemfile)\z/)
  FOR_TESTS = %r{\A(test|test-host|theorems|spec)/|/test/|/sig/}
  DIRECTIVE = /\A#(!|:| frozen_string_literal: |  ?(rigor|steep):| REQUIRED FOR PY32 COLD-BOOT)/
  CALLED_FROM_OUTSIDE = %w[advertising_report_callback heartbeat_callback initialize method_missing respond_to_missing? respond_to? []]
  DOCUMENTED_DIRS = %w[check aot apps bench docs lib pc spec test test-host theorems tools]

  def read(file) = File.read(File.join(ROOT, file), encoding: 'UTF-8')

  def tree(file) = (@trees ||= {})[file] ||= Prism.parse(read(file))

  def each_node(node, &blk)
    blk.call(node)
    node.compact_child_nodes.each { |child| each_node(child, &blk) }
  end

  def test_ruby_has_no_comment_but_a_directive
    found = RUBY.flat_map do |file|
      tree(file).comments.reject { |c| c.slice.match?(DIRECTIVE) }.map { |c| "#{file}:#{c.location.start_line} #{c.slice.lines.first.chomp}" }
    end
    assert_equal [], found
  end

  def test_c_and_swift_have_no_comment
    found = TRACKED.grep(/\.(c|h|swift)\z/).flat_map do |file|
      read(file).lines.each_with_index.filter_map { |line, i| "#{file}:#{i + 1} #{line.strip}" if line.match?(%r{(\A|\s)(//|/\*)}) }
    end
    assert_equal [], found
  end

  def test_ruby_compiles_without_a_warning
    verbose, stderr = $VERBOSE, $stderr
    $VERBOSE = true
    $stderr = StringIO.new
    RUBY.each { |file| RubyVM::InstructionSequence.compile(read(file), file) }
    warned = $stderr.string
    $VERBOSE = verbose
    $stderr = stderr
    assert_equal '', warned
  ensure
    $VERBOSE = verbose
    $stderr = stderr
  end

  def test_shell_scripts_parse
    scripts = TRACKED.select { |f| f.end_with?('.sh') || File.binread(File.join(ROOT, f), 32).to_s.match?(/\A#!.*\b(sh|bash)\n/) }
    assert_not_empty scripts
    scripts.each do |file|
      said, status = Open3.capture2e('bash', '-n', File.join(ROOT, file))
      assert status.success?, said
    end
  end

  def test_every_definition_is_used_outside_the_tests
    ships = TRACKED.reject { |f| f.match?(FOR_TESTS) || f.match?(/\.(md|json|lock)\z/) }
    words = Hash.new(0)
    ships.each { |file| File.binread(File.join(ROOT, file)).force_encoding('UTF-8').scrub.scan(/[A-Za-z_]\w*[?!]?/) { |word| words[word] += 1 } }
    defined = Hash.new { |all, name| all[name] = [] }
    (RUBY & ships).each { |file| definitions(file) { |name, line| defined[name] << "#{file}:#{line} #{name}" } }
    unused = defined.reject { |name, _| CALLED_FROM_OUTSIDE.include?(name) }.select { |name, places| words[name.delete_suffix('=')] <= places.size }
    assert_equal [], unused.values.flatten
  end

  def definitions(file)
    each_node(tree(file).value) do |node|
      case node
      when Prism::DefNode, Prism::ConstantWriteNode then yield node.name.to_s, node.location.start_line
      when Prism::CallNode
        next unless %i[attr_reader attr_writer attr_accessor].include?(node.name)
        node.arguments.arguments.each { |arg| yield arg.unescaped, node.location.start_line }
      end
    end
  end

  def documents = TRACKED.grep(/\.md\z/).reject { |f| f.start_with?('mrbgems/') }

  def test_documents_name_files_that_exist
    missing = documents.flat_map do |doc|
      read(doc).scan(/`([^`\n]+)`/).flatten.flat_map(&:split).filter_map do |word|
        path = word.sub(/:\d+\z/, '').chomp('/')
        next unless path.match?(%r{\A[\w.-]+(/[\w.-]+)+\z}) && DOCUMENTED_DIRS.include?(path[/\A[^\/]+/])
        next if [path, File.join(File.dirname(doc), path)].any? { |p| File.exist?(File.join(ROOT, p)) }
        "#{doc}: #{path}" unless system(*GIT, 'check-ignore', '-q', "#{path}/")
      end
    end
    assert_equal [], missing
  end

  def test_documents_name_tasks_that_exist
    listed, status = Open3.capture2(File.join(ROOT, 'bin/picorake'), '-T', chdir: ROOT)
    assert status.success?
    tasks = listed.scan(/^picorake (\S+)/).flatten.map { |t| t.sub(/\[.*/, '') }
    named = documents.flat_map { |doc| read(doc).scan(/bin\/picorake ((?:[a-z][a-z0-9_]*(?::[a-z0-9_]+)+ ?)+)/).flatten.flat_map(&:split).map { |t| [doc, t] } }
    assert_not_empty named
    assert_equal [], named.reject { |_, task| tasks.include?(task) }.map { |doc, task| "#{doc}: #{task}" }.uniq
  end
end
