# 次の年度を始める(年度を作る。デザインシステム「年度」)。締める・締めを解くは fiscal_periods/ の下。docs/adr/0043
class FiscalPeriodsController < ApplicationController
  def create
    period = FiscalPeriod.start_next!
    redirect_to year_switch_path(period.year), notice: "#{period.label}を始めました。前の年度の科目と部門・会員と役員・法人情報を写しました"
  end
end
