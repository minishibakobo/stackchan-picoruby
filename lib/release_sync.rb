require "json"
require "open3"
require "yaml"
require_relative "version"
require_relative "../check/sheet"

class ReleaseSync
  Finding = Struct.new(:name, :ok, :detail)
  PLACES = { "tools/device.rb" => "StackchanVersion.read(ROOT)", "tools/pc.rb" => "StackchanVersion.read(ROOT)", "Rakefile" => "APPLE_VERSION = File.read(File.expand_path(\"VERSION\"",
             "mrbgems/picoruby-stackchan-controller/mrbgem.rake" => "File.expand_path('../../VERSION', __dir__)", "pc/stackchan-pico/app/boot_daemon.rb" => "/VERSION\"",
             "apps/ios/project.yml" => "MARKETING_VERSION: ${STACKCHAN_VERSION}", "apps/watchos/project.yml" => "MARKETING_VERSION: ${STACKCHAN_VERSION}",
             "README.md" => "[`VERSION`](VERSION)" }.freeze
  RULES = %w[source_rules_test.rb check_sheet_test.rb version_test.rb].freeze

  def initialize(root:, version:, run: ->(*argv) { Open3.capture2e(*argv, chdir: root) })
    @root = root
    @version = version
    @run = run
  end

  def findings
    [["版の番号", :number], ["版を読む場所", :places], ["人間が済ませる事", :needs], ["mainと同じcommit", :commit], ["pinの公開", :pins],
     ["文書、skill、規律、検査票の対応表", :rules], ["robotの検査", :passed]].map do |name, check|
      detail = send(check)
      Finding.new(name, true, detail)
    rescue Behind => e
      Finding.new(name, false, e.message)
    end
  end

  class Behind < StandardError; end

  private

  def behind!(why) = raise(Behind, why)

  def number
    behind! "版は「0.0.0」の形で書く。渡された物: #{@version.inspect}" unless @version.match?(/\A\d+\.\d+\.\d+\z/)
    here = StackchanVersion.read(@root)
    behind! "VERSIONは#{here}。#{@version}に変えて、変更として検査票を通す" unless here == @version
    tags = git("tag", "--list", "v#{@version}")
    behind! "tag v#{@version}はもうある" unless tags.empty?
    here
  end

  def places
    missing = PLACES.reject { |path, words| File.read(File.join(@root, path)).include?(words) }.keys
    behind! "VERSIONを読んでいない: #{missing.join(', ')}" if missing.any?
    "#{PLACES.size}か所がVERSIONを読む"
  end

  def needs
    all = YAML.safe_load_file(File.join(@root, "release/needs.yml")).to_h
    open = all.fetch(@version, []).reject { |need| need["done"] == true }
    behind! open.map { |need| need["what"] }.join("、") if open.any?
    "残り無し"
  end

  def commit
    changed = git("status", "--porcelain")
    behind! "commitしていない変更がある:\n#{changed}" unless changed.empty?
    git("fetch", "--quiet", "origin", "main")
    head, main = git("rev-parse", "HEAD", "origin/main").split
    behind! "HEADは#{head[0, 7]}、origin/mainは#{main[0, 7]}。mergeされた物から打つ" unless head == main
    head[0, 7]
  end

  def pins
    out, status = @run.call("tools/check_deps_pushed.sh", "--pins-only")
    behind! out.lines.last(5).join unless status.success?
    "全部のpinがGitHubから取れる"
  end

  def rules
    failed = RULES.reject { |file| @run.call("ruby", "-Ilib", "-Itest-host", "test-host/#{file}").last.success? }
    behind! "合っていない: #{failed.join(', ')}" if failed.any?
    "#{RULES.size}つのtestが合格"
  end

  def passed
    report = Dir[File.join(@root, "check/results/*.json")].sort.reverse.map { |file| JSON.parse(File.read(file)) }.find { |r| r["verdict"] == "pass" && r["sheet"] }
    behind! "今の検査の定義で合格した記録が無い" unless report
    checked = report["sheet"]["root"]
    changes = DeviceCheck::Changes.new(@root, checked, "HEAD")
    sheet = DeviceCheck::Sheet.new(DeviceCheck.definition, changes.paths)
    behind! "#{report['stamp']}（#{checked[0, 7]}）の合格の後で、検査が要る物が変わった: #{(sheet.changed.map { |name| sheet.features[name]['name'] } + sheet.unlisted).join('、')}" if sheet.robot?
    waived = report["waived"].map { |name, w| "#{name}（#{w['reason']}）" }
    "#{report['stamp']}で合格#{"。人間が認めた失敗: #{waived.join('、')}" if waived.any?}"
  rescue ArgumentError => e
    behind! e.message
  end

  def git(*args)
    out, err, status = Open3.capture3("git", "-c", "safe.directory=#{@root}", "-C", @root, *args)
    behind! "git #{args.join(' ')}: #{err.strip}" unless status.success?
    out.strip
  end
end
