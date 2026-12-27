# 本人が届けるページ(ログインしない。デザインシステム「本人の届け」、docs/adr/0039)。
# ApplicationController を継がない(ログイン・年度・操作履歴を使わない)。いまの登録内容は出さない。
# URL の鍵(token)はログで伏せる(filter_parameters)。次のページや外に URL を渡さない(no-referrer)。
class SelfReportFormsController < ActionController::Base # standard:disable Rails/ApplicationController -- ログインなしのページ
  FIELDS = %i[postal_code address moved_year moved_month moved_day moved_certainty name name_kana changed_year changed_month changed_day email phone comment].freeze
  layout "public"
  before_action :private_page
  before_action :set_link, only: %i[new create]
  rate_limit to: 30, within: 3.minutes, with: -> { render plain: "しばらくしてからもう一度お試しください", status: :too_many_requests }

  def new
    @report = report_params
  end

  def create
    SelfReport.submit!(@link, params: report_params, unchanged: params[:unchanged].present?)
    redirect_to self_report_form_path, status: :see_other
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    flash.now[:alert] = e.message
    @report = report_params
    render :new, status: :unprocessable_content
  end

  # 届けたあとのページ
  def show
  end

  private

  # 欄の形でない値(文字だけなど)は、何も入れていないものとする
  def report_params = params.permit(report: FIELDS)[:report].to_h

  def set_link
    @link = PersonalLink.find_active(params[:token])
    return render :unusable, status: :not_found unless @link

    @person = @link.person
    @sealed = Document.visible_to(@person).exists?
  end

  def private_page
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Cache-Control"] = "no-store"
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
  end
end
