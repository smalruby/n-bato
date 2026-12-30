# 合計残高試算表(年度のまとめ・月ごと)。会計(年度)の画面から開く
class TrialBalancesController < ApplicationController
  before_action :load_trial_balance

  def show
    respond_to do |format|
      format.html
      format.pdf do
        @title = "合計残高試算表"
        @pdf = true
        send_data PdfRenderer.render(render_to_string(:print, formats: [:html], layout: "print")),
          filename: "#{@fiscal_year.year}-trial-balance#{"-%02d" % @month if @month}.pdf", type: "application/pdf", disposition: "inline"
      end
    end
  end

  private

  def load_trial_balance
    @fiscal_year = FiscalYear.new(Integer(params[:fiscal_year_year]))
    @month = params[:month].presence&.to_i
    @trial = Ledger::TrialBalance.new(Ledger::Book.new.statement(@fiscal_year.year), month: @month)
    @organization = Organization.current
  rescue ArgumentError => e
    redirect_to fiscal_years_path, alert: e.message
  end
end
