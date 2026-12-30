# 年度の締めを解く(イベントを作る)。docs/adr/0043
class FiscalPeriods::ReopeningsController < ApplicationController
  def create
    period = FiscalPeriod.find_by!(year: params[:fiscal_period_year])
    FiscalPeriod::Reopening.reopen!(period, reason: params[:reason], by: Current.user)
    redirect_to fiscal_year_path(period.year), notice: "#{period.label}の締めを解きました(理由は変更の記録に残りました)。直したら、もう一度締めてください"
  rescue ArgumentError => e
    redirect_to fiscal_year_path(params[:fiscal_period_year]), alert: e.message
  end
end
