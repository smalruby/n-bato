# 本人の届けを認めた(イベントを作る)。docs/adr/0008・0039
class SelfReports::ApprovalsController < ApplicationController
  def create
    report = SelfReport.find(params[:self_report_id])
    SelfReport::Approval.approve!(report, by: Current.user)
    redirect_to self_reports_path, notice: "#{report.person.name}さんの届けを認めて記録しました(元に戻せない操作です)"
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    redirect_to self_reports_path, alert: e.message
  end

  private

  def audit_scope = "self_reports"
end
