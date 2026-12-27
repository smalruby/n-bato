module Ledger
  # 決算報告書(会計王の決算書の出力に準じた書式の冊子)の行を作る。#128
  # 所轄庁に出す様式の計算書類は Ledger::Report。数字はどちらも YearStatement から取る(同じ数字になる)。
  #
  # 行は 科目 + 金額 3 列(内訳 → 小計 → 合計)。amounts と rules は列の番号(1〜3)がキー。
  # rules: 金額の下の線。:single(次の行で合計する)か :double(最後の合計)。
  class Settlement
    Row = Data.define(:label, :indent, :amounts, :rules, :part) do
      def part? = part
    end
    # 事業費の内訳の 1 枚。columns は部門の名前、rows は [名前, 金額の並び, 種類(:heading・:item・:subtotal・:total)]
    BreakdownSheet = Data.define(:columns, :rows)

    PAGES = %w[cover balance_sheet inventory activity notes breakdown].freeze
    # 事業費の内訳の 1 枚に並べる列の数(最後の 1 枚は、合計の列を足して 1 つ多くてよい)
    COLUMNS_PER_SHEET = 5

    attr_reader :statement

    def initialize(statement) = @statement = statement

    def balance_sheet
      build do
        assets_and_liabilities
        part "《正味財産の部》"
        row "前期繰越正味財産", 1, 2 => statement.opening_net_assets
        row "当期正味財産増減額", 1, 2 => statement.net_assets_change
        rule 2
        row "正味財産合計", 2, 3 => statement.closing_net_assets
        rule 3
        row "負債及び正味財産合計", 3, 3 => statement.closing_liabilities_total + statement.closing_net_assets
        rule 3, :double
      end
    end

    def inventory
      build do
        assets_and_liabilities assets_rule: nil
        rule 3
        row "", 0
        row "正味財産", 3, 3 => statement.closing_net_assets
        rule 3, :double
      end
    end

    def activity
      build do
        revenues
        row "【経常費用】", 0
        expenses "program_expense", "事業費"
        expenses "admin_expense", "管理費"
        rule 2
        row "経常費用　計", 6, 3 => statement.expense_total
        rule 3
        row "当期経常増減額", 7, 3 => statement.ordinary_change
        extraordinary "経常外収益"
        extraordinary "経常外費用"
        rule 3
        row "税引前当期正味財産増減額", 4, 3 => statement.change_before_tax
        row "法人税、住民税及び事業税", 4, 3 => statement.tax_total unless statement.tax_total.zero?
        rule 3
        row "当期正味財産増減額", 5, 3 => statement.net_assets_change
        row "前期繰越正味財産額", 5, 3 => statement.opening_net_assets
        rule 3
        row "次期繰越正味財産額", 5, 3 => statement.opening_net_assets + statement.net_assets_change
        rule 3, :double
      end
    end

    # 定款の事業(事業費の区分)
    def programs = @programs ||= Department.in_year(statement.year).ordered.reject(&:admin?).select(&:program_number)

    # 事業費の内訳(科目 × 部門)。部門が多いときは何枚かに分け、最後の列を合計にする。
    # 事業でも管理でもない部門や、部門の無い仕訳があれば、その列も足す(合計が事業費の計と合うように)
    def breakdown
      amounts = statement.activity_by_department.select { |(a, _), v| a.category == "program_expense" && !v.zero? }
      accounts = amounts.keys.map(&:first).uniq.sort_by(&:code)
      used = amounts.keys.map(&:last).uniq
      admin = Department.in_year(statement.year).find_by(code: Department::ADMIN_CODE)
      departments = programs + [admin].compact + (used - programs - [admin]).sort_by { it&.code || 0 }
      columns = departments.map { |d| [d&.display_name || "部門なし", ->(list) { list.sum { |a| amounts.fetch([a, d], 0) } }] }
      columns << ["合計", ->(list) { list.sum { |a| departments.sum { |d| amounts.fetch([a, d], 0) } } }]

      sheets(columns).map { |part| BreakdownSheet.new(columns: part.map(&:first), rows: breakdown_rows(accounts, part.map(&:last))) }
    end

    private

    def build
      @rows = []
      yield
      @rows
    end

    def part(label) = @rows << Row.new(label:, indent: 0, amounts: {}, rules: {}, part: true)
    def row(label, indent, amounts = {}) = @rows << Row.new(label:, indent:, amounts:, rules: {}, part: false)

    # いちばん下の行の金額に線を引く
    def rule(column, style = :single)
      last = @rows.pop
      @rows << last.with(rules: last.rules.merge(column => style))
    end

    # 貸借対照表の資産合計は最後の合計(二重線)、財産目録では負債を引く前の数字なので線を引かない
    def assets_and_liabilities(assets_rule: :double)
      part "《資産の部》"
      balance_sections "asset", [["流動資産", :current_asset?], ["固定資産", nil]]
      row "資産合計", 6, 3 => statement.closing_assets_total
      rule 3, assets_rule if assets_rule
      part "《負債の部》"
      balance_sections "liability", [["流動負債", :current_liability?], ["固定負債", nil]]
      row "負債合計", 3, 3 => statement.closing_liabilities_total
    end

    # 流動・固定ごとに、小区分(現金・預金など)に分けて並べる。流動は残高が無くても 0 で出し、固定は残高があるときだけ出す
    def balance_sections(category, sections)
      items = statement.closing_balances.select { |a, _| a.category == category }.sort_by { |a, _| a.code }
      current, fixed = items.partition { |a, _| a.public_send(sections.first.last) }
      [[sections.first.first, current], [sections.last.first, fixed]].each_with_index do |(name, accounts), i|
        next if i.positive? && accounts.empty?

        row "【#{name}】", 1
        accounts.group_by { |a, _| a.group_name.to_s }.each { |group, list| balance_group(group, name, list) }
        row "#{name}合計", accounts.empty? ? 2 : 5, 2 => accounts.sum(&:last)
      end
      rule 2
    end

    def balance_group(group, section, list)
      named = group.present? && group != section
      row "（#{group}）", 2 if named
      list.each { |a, v| row a.display_name, 3, 1 => v }
      rule 1
      return unless named

      row "#{group} 計", 4, 1 => list.sum(&:last)
      rule 1
    end

    # 区分ごとに、科目が 1 つなら小計の列へ、2 つ以上なら内訳の列に並べて最後の行に小計を書く。金額の無い区分は出さない
    def revenues
      row "【経常収益】", 0
      groups = accounts_of("revenue").group_by { |a, _| a.activity_group }
      groups.each do |group, list|
        row "【#{group}】", 1
        list.each_with_index do |(a, v), i|
          last = i == list.size - 1
          row a.display_name, 2, {1 => ((list.size > 1) ? v : nil), 2 => (last ? list.sum(&:last) : nil)}.compact
        end
        rule 1 if list.size > 1
      end
      rule 2 if groups.any?
      row "経常収益　計", 4, 3 => statement.revenue_total
    end

    def expenses(category, name)
      row "【#{name}】", 1
      %w[人件費 その他経費].each do |group|
        list = accounts_of(category).select { |a, _| a.activity_group == group }
        row "（#{group}）", 2
        list.each { |a, v| row a.display_name, 3, 1 => v }
        rule 1 if list.any?
        row "#{group}計", 4, 1 => list.sum(&:last)
        rule 1
      end
      row "#{name}　計", 5, 2 => statement.total(category)
    end

    def extraordinary(name)
      list = accounts_of("extraordinary").select { |a, _| a.activity_group == name }
      row "【#{name}】", 0
      list.each { |a, v| row a.display_name, 2, 2 => v }
      rule 2 if list.any?
      row "#{name}　計", 2, 3 => list.sum(&:last)
    end

    def accounts_of(category) = statement.activity_amounts.select { |a, _| a.category == category }.sort_by { |a, _| a.code }

    # 合計の列だけが 1 枚に残らないように、最後の 1 枚は 1 列多くてよい
    def sheets(columns)
      body = columns[0...-1].each_slice(COLUMNS_PER_SHEET).to_a
      body = [[]] if body.empty?
      body[-1] += [columns.last]
      body
    end

    def breakdown_rows(accounts, sums)
      rows = %w[人件費 その他経費].flat_map do |group|
        list = accounts.select { |a| a.activity_group == group }
        [["（#{group}）", nil, :heading]] +
          list.map { |a| [a.display_name, sums.map { it.call([a]) }, :item] } +
          [["#{group}計", sums.map { it.call(list) }, :subtotal]]
      end
      rows << ["合計", sums.map { it.call(accounts) }, :total]
    end
  end
end
