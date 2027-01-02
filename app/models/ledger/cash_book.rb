module Ledger
  # 現金出納帳・預金出納帳(1 つの科目の、年度のまとめか 1 か月)。元帳と同じ数字を、収入・支出・残高で出す。
  class CashBook
    Month = Data.define(:number, :rows) do
      def income = rows.sum { it[:debit] }
      def expense = rows.sum { it[:credit] }
      def closing = rows.last[:balance]
    end

    # その年度に残高か動きのある、現金・預金の科目
    def self.accounts(statement)
      (statement.opening_balances.keys | statement.movements.keys).select(&:cash_or_deposit?).sort_by(&:code)
    end

    attr_reader :account, :period, :opening, :rows

    def initialize(book, account, period)
      @account = account
      @period = period
      ledger = book.account_ledger(account, period.fiscal_year.year)
      before, rest = ledger[:rows].partition { it[:entry].entry_date < period.starts_on }
      @opening = before.any? ? before.last[:balance] : ledger[:opening]
      @rows = rest.select { period.cover?(it[:entry].entry_date) }
    end

    def title = account.cash_book_title
    def months = rows.group_by { it[:entry].entry_date.month }.map { |number, list| Month.new(number:, rows: list) }
    def income = rows.sum { it[:debit] }
    def expense = rows.sum { it[:credit] }
    def closing = opening + income - expense
  end
end
