# ログインしない人が開くページの共通の守り(docs/adr/0039・0041)。URL を次のページや外に渡さず、残さない。
class SelfReportForms::BaseController < ActionController::Base # standard:disable Rails/ApplicationController -- ログインなしのページ
  layout "public"
  before_action :private_page

  private

  def private_page
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Cache-Control"] = "no-store"
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
  end

  # 本人のメールに送った、短い間だけの URL(PersonalLink の documents の鍵)から、見る人を決める
  def set_viewer
    @link = PersonalLink.find_for_documents(params[:token])
    return render("self_report_forms/sealed_documents/expired", status: :not_found) unless @link

    @person = @link.person
    @documents = Document.visible_to(@person)
  end
end
