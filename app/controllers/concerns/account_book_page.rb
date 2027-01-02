# 会計の帳簿の画面(合計残高試算表・仕訳帳・出納帳)に共通のこと: 年度と期間(month: 4〜3。省くと年度のまとめ)を読み、画面と PDF で出す
module AccountBookPage
  extend ActiveSupport::Concern

  included do
    before_action :load_period
  end

  private

  def load_period
    @fiscal_year = FiscalYear.new(Integer(params[:fiscal_year_year]))
    @period = Ledger::Period.new(fiscal_year: @fiscal_year, month: params[:month].presence&.to_i)
    @book = Ledger::Book.new
    @statement = @book.statement(@fiscal_year.year)
    @organization = Organization.current
  rescue ArgumentError => e
    redirect_to fiscal_years_path, alert: e.message
  end

  # name: PDF のファイルの名前(年度と月を付ける)
  def respond_with_book(title, name)
    @title = title
    respond_to do |format|
      format.html
      format.pdf do
        @pdf = true
        send_data PdfRenderer.render(render_to_string(:print, formats: [:html], layout: "print")),
          filename: "#{@fiscal_year.year}-#{name}#{"-%02d" % @period.month if @period.month}.pdf", type: "application/pdf", disposition: "inline"
      end
    end
  end
end
