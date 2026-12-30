module Ledger
  # 合計残高試算表(年度のまとめか、1 か月)。会計王の合計残高試算表と同じ、前残・借方・貸方・残高の並び。
  # 数字は YearStatement(貸借対照表・活動計算書のもと)の期首残高と仕訳から作る。残高は、その科目の通常の向きをプラスにする。
  class TrialBalance
    Row = Data.define(:account, :opening, :debit, :credit) do
      def closing = opening + (account.debit_normal? ? debit - credit : credit - debit)
    end
    Section = Data.define(:label, :rows) do
      def opening = rows.sum(&:opening)
      def debit = rows.sum(&:debit)
      def credit = rows.sum(&:credit)
      def closing = rows.sum(&:closing)
    end

    MONTHS = [4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3].freeze

    attr_reader :statement, :month

    # month: 4〜3。省くと年度のまとめ
    def initialize(statement, month: nil)
      raise ArgumentError, "月が分かりません" unless month.nil? || month.in?(MONTHS)

      @statement = statement
      @month = month
    end

    def starts_on = if month
                      Date.new((month >= 4) ? statement.year : statement.year + 1, month, 1)
                    else
                      statement.fiscal_year.starts_on
                    end

    def ends_on = month ? starts_on.end_of_month : statement.fiscal_year.ends_on

    # 動きか残高のある科目を、コードの順に並べる
    def rows
      @rows ||= begin
        before, rest = statement.entries.partition { it.entry_date < starts_on }
        opening = Hash.new(0).merge(statement.opening_balances, YearStatement.new(statement.fiscal_year, {}, before).movements) { |_, a, b| a + b }
        debit, credit = Hash.new(0), Hash.new(0)
        rest.each do |e|
          next if e.entry_date > ends_on

          debit[e.debit_account] += e.amount
          credit[e.credit_account] += e.amount
        end
        (opening.keys | debit.keys | credit.keys).sort_by(&:code)
          .map { Row.new(account: it, opening: opening[it], debit: debit[it], credit: credit[it]) }
          .reject { [it.opening, it.debit, it.credit].all?(&:zero?) }
      end
    end

    # 区分ごと。経常外は、収益と費用で向きが違うので分ける
    def sections
      rows.group_by { |r| (r.account.category == "extraordinary") ? r.account.activity_group : r.account.category_label }
        .sort_by { |_, list| [Account::CATEGORIES.keys.index(list.first.account.category), list.first.account.code] }
        .map { |label, list| Section.new(label:, rows: list) }
    end

    def debit_total = rows.sum(&:debit)
    def credit_total = rows.sum(&:credit)

    # 正味財産(資産 − 負債)。前残と残高のそれぞれで出す
    def opening_net_assets = balance_of("asset", :opening) - balance_of("liability", :opening)
    def closing_net_assets = balance_of("asset", :closing) - balance_of("liability", :closing)

    private

    def balance_of(category, column) = rows.select { it.account.category == category }.sum(&column)
  end
end
