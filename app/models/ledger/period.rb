module Ledger
  # 帳簿の期間。年度のまとめか、1 か月(month: 4〜3)。試算表・仕訳帳・出納帳で同じものを使う
  Period = Data.define(:fiscal_year, :month) do
    def initialize(fiscal_year:, month: nil)
      raise ArgumentError, "月が分かりません" unless month.nil? || month.in?(Period::MONTHS)

      super
    end

    def starts_on
      return fiscal_year.starts_on unless month

      Date.new((month >= 4) ? fiscal_year.year : fiscal_year.year + 1, month, 1)
    end

    def ends_on = month ? starts_on.end_of_month : fiscal_year.ends_on
    def cover?(date) = (starts_on..ends_on).cover?(date)
    def label = month ? "#{month}月" : "年度のまとめ"
  end
  Period::MONTHS = [4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3].freeze
end
