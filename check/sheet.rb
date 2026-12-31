require "yaml"
require "open3"

module DeviceCheck
  DEFINITION = File.expand_path("definition.yml", __dir__)
  LOCK_PLACES = %w[check/lock.yml acceptance/lock.yml].freeze

  def self.definition = YAML.safe_load_file(DEFINITION)

  def self.not_by_person(definition, keys)
    return "" if keys.empty?
    out = +"\n## 今回は人が見ない事（合格ではない）\n\n| 項目 | 機械が見る事 | 誰も見ない事 | 理由 |\n|---|---|---|---|\n"
    keys.each do |key|
      item = definition["not_by_person"].fetch(key)
      out << "| #{item['name']}（#{key}） | #{item['auto'].empty? ? 'なし' : item['auto'].join('、')} | #{item['unseen']} | #{item['why']} |\n"
    end
    out
  end

  class Changes
    attr_reader :base, :head, :paths, :why

    def self.pins(lock, under = "lock")
      return { under => lock } unless lock.is_a?(Hash)
      lock.flat_map { |name, value| pins(value, "#{under}/#{name}").to_a }.to_h
    end

    def initialize(root, base, head = nil, why = nil)
      @root = root
      @base = commit(base)
      @head = head && commit(head)
      @why = why
      @paths = (files - LOCK_PLACES + moved_pins).uniq.sort
    end

    private

    def git(*args)
      out, err, status = Open3.capture3("git", "-c", "safe.directory=#{@root}", "-C", @root, *args)
      raise ArgumentError, "git #{args.join(' ')}: #{err.strip}" unless status.success?
      out.force_encoding("UTF-8")
    end

    def commit(name) = git("rev-parse", "--verify", "#{name}^{commit}").strip

    def files
      fields = git("diff", "--name-status", "-M", "-z", @base, *@head).split("\0")
      found = []
      until fields.empty?
        status = fields.shift
        old = fields.shift
        found << (status.start_with?("R", "C") ? fields.shift : old)
      end
      found + (@head ? [] : git("ls-files", "-z", "--others", "--exclude-standard").split("\0"))
    end

    def moved_pins
      before = Changes.pins(lock_at(@base))
      after = Changes.pins(@head ? lock_at(@head) : YAML.safe_load_file(File.join(@root, LOCK_PLACES.first)))
      (before.to_a - after.to_a | after.to_a - before.to_a).map(&:first)
    end

    def lock_at(commit)
      place = LOCK_PLACES.find { |path| !git("ls-tree", commit, "--", path).empty? }
      place ? YAML.safe_load(git("show", "#{commit}:#{place}")) : {}
    end
  end

  class Sheet
    FLAGS = File::FNM_PATHNAME | File::FNM_DOTMATCH | File::FNM_EXTGLOB
    SECTIONS = { "changed" => "変えた機能の動作確認", "near" => "関連する回帰", "fixed" => "固定の回帰" }.freeze

    attr_reader :paths, :unlisted, :changed, :near

    def initialize(definition, paths, base: nil, head: nil, why: nil)
      @definition = definition
      @paths = paths
      @base, @head, @why = base, head, why
      @homes = paths.reject { |path| match?(definition["no_robot"], path) }.to_h { |path| [path, home(path)] }
      @unlisted = @homes.select { |_, found| found.nil? }.keys
      found = @homes.values.compact.flatten
      @changed = features.keys.select { |name| @unlisted.any? || found.include?(name) }
      @near = features.keys & @changed.flat_map { |name| features[name]["near"] } - @changed
      @sections = sections
      most = definition["rules"]["human_at_most"]
      raise ArgumentError, "人が見る項目が#{human.size}個ある。#{most}個まで" if human.size > most
    end

    def features = @definition["features"]
    def robot? = !@homes.empty?
    def auto(section = nil) = @definition["auto"].keys.select { |name| section ? @sections[name] == section : @sections.key?(name) }
    def group(name) = @definition["auto"].fetch(name)["group"]

    def human(section = nil)
      return [] unless robot?
      fixed = @definition["rules"]["fixed_human"]
      of_changed = @changed.flat_map { |name| features[name]["human"] }
      wanted = { nil => fixed | of_changed, "changed" => of_changed, "fixed" => fixed - of_changed, "near" => [] }.fetch(section)
      (fixed | @definition["human"].keys) & wanted
    end

    def not_by_person = robot? ? @definition["not_by_person"].keys & @changed.flat_map { |name| features[name]["not_by_person"].to_a } : []

    def title(key) = "#{number(key)}. #{@definition['human'].fetch(key)['name']}（#{key}）"

    def desk
      @definition["desk"].select { |_, entry| @paths.any? { |path| match?(entry["files"], path) } }.keys
    end

    def left_out
      noises = @changed.any? { |name| features[name]["sound"] }
      autos = @definition["auto"].keys - auto
      autos.map do |name|
        quiet = @definition["auto"][name]["noise"] && !noises
        [name, quiet ? "マイクも音も変えていない（雑音を鳴らす項目）" : unchanged("auto", name)]
      end + (@definition["human"].keys - human).map { |key| ["人: #{key}", unchanged("human", key)] } +
        (@definition["not_by_person"].keys - not_by_person).map { |key| ["人が見ない事: #{key}", unchanged("not_by_person", key)] }
    end

    def to_h
      { "base" => @base, "head" => @head, "why" => @why, "changed" => @changed, "near" => @near, "unlisted" => @unlisted,
        "auto" => auto, "human" => human, "not_by_person" => not_by_person }
    end

    def markdown
      out = +"# 検査票\n\n"
      out << "- 比べる元: #{@base ? "`#{@base[0, 7]}`" : 'なし'}#{"（#{@why}）" if @why}\n"
      out << "- 見る物: #{@head ? "`#{@head[0, 7]}`" : 'いまの作業tree'}\n"
      out << "- 変えた機能: #{names(@changed)}\n- 関連する機能: #{names(@near)}\n"
      out << "- 対応表に無いfileがあるので、全部の機能を検査する: #{@unlisted.map { |path| "`#{path}`" }.join(', ')}\n" if @unlisted.any?
      out << "\n## 机上検査\n\n" << list(desk.map { |command| "`#{command}`" })
      return out << "\nrobotにもappにも載らない変更なので、実機の自動検査と受け入れ検査は要らない。\n" unless robot?
      SECTIONS.each { |key, title| out << section(key, title) }
      out << DeviceCheck.not_by_person(@definition, not_by_person)
      out << "\n## 今回見ない物と理由\n\n| 項目 | 理由 |\n|---|---|\n" << left_out.map { |name, why| "| #{name} | #{why} |\n" }.join
      out << "\n" << instructions
    end

    def instructions
      items = human.map { |key| [key, @definition["human"][key]] }
      out = +"## 受け入れ検査の手順（1枚だけ、#{items.size}項目）\n\n"
      out << "急がなくて良い。準備ができてから始まり、何度でもやり直せる。\n\n| 番号 | する事 | こうなれば良い | 鳴る音 | 終わる時 |\n|---|---|---|---|---|\n"
      items.each { |key, item| out << "| #{title(key)} | #{item.values_at('do', 'good', 'sound', 'end').join(' | ')} |\n" }
      items.each { |key, item| out << "\n#{number(key)}番の始める前に流す命令: `#{item['prepare']}`\n" if item["prepare"] }
      out
    end

    def number(key) = human.index(key) + 1

    private

    def match?(patterns, path) = patterns.any? { |pattern| File.fnmatch?(pattern, path, FLAGS) }

    def home(path)
      return features.keys if match?(@definition["everything"], path)
      own = features.select { |_, feature| match?(feature["files"], path) }.keys
      of_shared = @definition["shared"].select { |entry| match?(entry["files"], path) }.flat_map { |entry| entry["features"] }
      found = own | of_shared
      found.empty? ? nil : found
    end

    def sections
      return {} unless robot?
      noises = @changed.any? { |name| features[name]["sound"] }
      wanted = { "changed" => @changed.flat_map { |name| features[name]["auto"] }, "near" => @near.flat_map { |name| features[name]["auto"] },
                 "fixed" => @definition["rules"]["fixed_auto"] }
      wanted.each_with_object({}) do |(key, items), chosen|
        items = items.reject { |name| @definition["auto"].fetch(name)["noise"] } unless noises
        items.flat_map { |name| [name, *needs(name)] }.each { |name| chosen[name] ||= key }
      end
    end

    def needs(name) = @definition["auto"].fetch(name)["needs"].to_a.flat_map { |need| [need, *needs(need)] }

    def unchanged(kind, item)
      owners = features.select { |_, feature| feature[kind].to_a.include?(item) }.keys
      near = owners & @near
      return "「#{names(near)}」は関連だけなので、自動検査だけで見る" if kind == "human" && near.any?
      "「#{names(owners)}」を変えていない"
    end

    def names(keys) = keys.empty? ? "なし" : keys.map { |key| features[key]["name"] }.join("、")

    def list(lines) = lines.empty? ? "- なし\n" : lines.map { |line| "- #{line}\n" }.join

    def section(key, title)
      out = +"\n## #{title}\n\n| 段階 | 項目 | 確かめる事 |\n|---|---|---|\n"
      auto(key).each { |name| out << "| 自動 | #{name} | #{@definition['auto'][name]['checks']} |\n" }
      human(key).each { |name| out << "| 人 | #{title(name)} | #{@definition['human'][name]['good']} |\n" }
      return "\n## #{title}\n\n- なし\n" if auto(key).empty? && human(key).empty?
      out
    end
  end
end
