# 本人の届けを認めなかった(イベントを作る)。docs/adr/0008・0039
class SelfReports::RejectionsController < ApplicationController
  def create
    report = SelfReport.find(params[:self_report_id])
    SelfReport::Rejection.reject!(report, reason: params[:reason], by: Current.user)
    redirect_to self_reports_path, notice: "認めないことにしました(元に戻せない操作です)"
  rescue ArgumentError => e
    redirect_to self_reports_path, alert: e.message
  end

  private

  def audit_scope = "self_reports"
end
