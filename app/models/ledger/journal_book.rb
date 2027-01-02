module Ledger
  # 仕訳帳(年度のまとめか、1 か月)。日付の順に、月ごとの計を付けて並べる。
  # 取り消した仕訳は帳簿に数えない(docs/adr/0026)ので、伝票番号が飛ぶ。その番号を cancelled_slips で出す。
  class JournalBook
    Month = Data.define(:number, :entries) do
      def total = entries.sum(&:amount)
    end

    attr_reader :period

    def initialize(statement, period)
      @statement = statement
      @period = period
    end

    def entries = @entries ||= Book.in_order(@statement.entries.select { period.cover?(it.entry_date) })
    def months = entries.group_by { it.entry_date.month }.map { |number, list| Month.new(number:, entries: list) }
    def total = entries.sum(&:amount)

    def cancelled_slips
      JournalEntry.cancelled.where(entry_date: period.starts_on..period.ends_on).distinct.order(:slip_number).pluck(:slip_number)
    end
  end
end
