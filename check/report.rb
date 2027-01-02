module DeviceCheck
  module Report
    VERDICTS = { "pass" => "合格", "fail" => "不合格", "incomplete" => "途中" }.freeze
    ANSWERS = { "y" => "良い", "n" => "だめ" }.freeze

    def mark(ok) = { true => "良", false => "失敗", nil => "未実施" }[ok]

    def line_of(text) = text.to_s.lines.first.to_s.strip

    def table(title, steps)
      out = +"\n## #{title}\n\n| 項目 | 結果 | 詳細 |\n|---|---|---|\n"
      steps.each { |s| out << "| #{s['name']} | #{mark(s['ok'])}#{"（#{s['before'].size + 1}回目）" if s['before']} | #{line_of(s['detail'])} |\n" }
      out
    end

    def last_time(name)
      @earlier.each do |report|
        parts = report.values_at("auto", "iphone", "check", "darwin").compact
        found = parts.flat_map { |part| part["steps"] }.find { |s| s["name"] == name && !s["ok"].nil? }
        return [report["stamp"], found] if found
      end
      nil
    end

    def last_value(key, item)
      report = @earlier.find { |r| r.dig("auto", "values", key, item) }
      report && report.dig("auto", "values", key, item)
    end

    def differences
      steps.reject { |s| s["ok"].nil? }.filter_map do |s|
        stamp, old = last_time(s["name"])
        next "| #{s['name']} | 初めて | #{mark(s['ok'])} |\n" unless old
        "| #{s['name']} | #{mark(old['ok'])}（#{stamp}） | #{mark(s['ok'])} |\n" unless old["ok"] == s["ok"]
      end
    end

    def outside?(about, value)
      about["at_most"] && value > about["at_most"] || about["at_least"] && value < about["at_least"] || false
    end

    def reference_rows
      values = @report.dig("auto", "values").to_h
      values.flat_map do |key, items|
        about = @definition["references"].fetch(key)
        goal = [about["at_most"]&.then { |n| "#{n}以下" }, about["at_least"]&.then { |n| "#{n}以上" }].compact.join("、")
        items.map do |item, value|
          "| #{about['name']} | #{item} | #{value} #{about['unit']}#{' 目安の外' if outside?(about, value)} | #{last_value(key, item) || '—'} | #{goal.empty? ? '—' : goal} |\n"
        end
      end
    end

    def not_run
      steps.select { |s| s["ok"].nil? }.map { |s| [s["name"], line_of(s["detail"])] } +
        (wanted("auto") - steps.map { |s| s["name"] }).map { |name| [name, "まだ流していない"] } +
        [wanted("human").count { |key| !@report["human"].dig(key, "answer") }].reject(&:zero?).map { |n| ["受け入れ検査の#{n}項目", "まだ人間が見ていない"] }
    end

    def rows(title, head, lines, none)
      return "\n## #{title}\n\n#{none}\n" if lines.empty?
      "\n## #{title}\n\n| #{head.join(' | ')} |\n|#{'---|' * head.size}\n#{lines.join}"
    end

    def pins
      fw = firmware
      short = ->(names) { names.to_h.map { |name, sha| "#{name} `#{sha[0, 7]}`" } }
      parts = short.(fw.slice("R2P2-ESP32").merge(@lock.slice("picoruby"))) + short.(fw["repos"]) + short.(fw["aot"])
      out = "\n## pin\n\n- stackchan-picoruby `#{@report['root'].to_s[0, 7]}`\n- firmware: #{parts.join(', ')}, app `#{fw['app']}`\n"
      darwin = @lock["darwin"]
      out += "- darwin: #{short.(darwin.slice('R2P2-darwin')).join(', ')}\n" if darwin
      out + "\nrobotのreset: #{@report['resets']}回\n"
    end

    def human_rows
      wanted("human").each_with_index.map do |key, i|
        h = @report["human"][key].to_h
        "| #{i + 1}. #{@definition['human'].fetch(key)['name']}（#{key}） | #{ANSWERS[h['answer']] || '未実施'} | #{line_of(h['said'])} | #{line_of(h['seen'])} |\n"
      end
    end

    def timing_rows
      timings = @report.values_at("auto", "iphone").compact.flat_map { |part| part["timings"].to_a }
      timings.reject { |_, xs| xs.empty? }.map { |series, xs| "| #{series} | #{format('%.3f', self.class.median(xs))} |\n" }
    end

    def filter_rows
      @report["filters"].to_a.map { |f| "| #{f['filter']} | #{f['aec_us']} | #{f['aec_us_max']} | #{f['left_percent']} % | #{f['own_cuts']} |\n" }
    end

    def markdown
      sheet = @report["sheet"]
      out = +"# 実機の検査 #{@report['stamp']}\n\n**verdict: #{@report['verdict']}（#{VERDICTS[@report['verdict']]}）**\n"
      if sheet
        out << "\n- 検査票: `#{sheet['base'].to_s[0, 7]}`から`#{sheet['root'].to_s[0, 7]}`まで。変えた機能: #{sheet['changed'].map { |name| @definition['features'].fetch(name)['name'] }.join('、')}\n"
      end
      waived = @report["waived"].map { |name, w| "| #{name} | #{line_of(w['detail'])} | #{w['reason']} |\n" }
      failures = steps.select { |s| s["ok"] == false && !@report["waived"].key?(s["name"]) }.map { |s| "| #{s['name']} | #{line_of(s['detail'])} |\n" }
      out << rows("失敗", %w[項目 詳細], failures, "なし") if steps.any?
      out << rows("人間が認めた失敗", %w[項目 失敗 理由], waived, "なし") if waived.any?
      out << rows("前回との差", %w[項目 前回 今回], differences, "なし") if steps.any?
      out << rows("参考値", %w[値 項目 今回 前回 目安], reference_rows, "なし") if @report["auto"]
      out << rows("未実施", %w[項目 理由], not_run.map { |name, why| "| #{name} | #{why} |\n" }, "なし") if sheet
      out << rows("受け入れ検査（人間の返事）", %w[項目 返事 だめだった事 機械が読んだ値], human_rows, "なし") if sheet
      out << DeviceCheck.not_by_person(@definition, wanted("not_by_person").to_a)
      out << table("実機の自動検査", steps) if steps.any?
      out << table("iPhoneの準備", @report["iphone"]["prepare"]["steps"]) if @report["iphone"]
      out << table("deploy", @report["deploy"]["steps"]) if @report["deploy"]
      out << rows("往復時間（中央値、秒、#{@rounds}回）", %w[命令 秒], timing_rows, "なし") if timing_rows.any?
      out << rows("反響を消すfilterの比べ", ["filter", "aec_us", "aec_us_max", "残った自分の音", "自分で止まった回数（#{Runner::FILTER_TELLS}回中）"], filter_rows, "なし") if filter_rows.any?
      out << pins
    end
  end
end
