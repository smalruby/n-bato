# 締めを解いた年度を、会計(年度)の画面から締め直す(イベントを作る)。docs/adr/0043
# はじめて締めるのは、手続き「事業報告書等の提出」の手順から。
class FiscalPeriods::ClosingsController < ApplicationController
  def create
    period = FiscalPeriod.find_by!(year: params[:fiscal_period_year])
    if period.closings.empty?
      return redirect_to(fiscal_year_path(period.year), alert: "はじめて締めるときは、手続き「事業報告書等の提出」から締めてください")
    end
    return redirect_to(fiscal_year_path(period.year), alert: period.close_blocked_reason.message) if period.close_blocked_reason

    FiscalPeriod::Closing.close!(period, by: Current.user)
    redirect_to fiscal_year_path(period.year), notice: "#{period.label}を締め直しました"
  rescue ArgumentError => e
    redirect_to fiscal_year_path(params[:fiscal_period_year]), alert: e.message
  end
end
