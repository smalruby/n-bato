# 決算報告書(会計王の書式に準じた冊子。#128)の書き方
module SettlementHelper
  # 金額。マイナスは「△ 1,234」
  def settlement_yen(amount)
    return "" if amount.nil?

    amount.negative? ? "△ #{number_with_delimiter(-amount)}" : number_with_delimiter(amount)
  end

  # 「2026年 3月31日」(月と日は 2 桁の幅にそろえる)
  def settlement_date(date) = "#{date.year}年#{date.month.to_s.rjust(2)}月#{date.day.to_s.rjust(2)}日"
end
