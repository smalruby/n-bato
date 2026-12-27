# 本人が押した書類の一覧(ログインなし。docs/adr/0041)。
# 本人専用の URL だけでは見せない。create で、短い間だけの URL を登録済みのメールに送り、そこから開いてもらう。
class SelfReportForms::SealedDocumentsController < SelfReportForms::BaseController
  rate_limit to: 5, within: 10.minutes, only: :create, with: -> { render plain: "しばらくしてからもう一度お試しください", status: :too_many_requests }
  before_action :set_viewer, only: :index

  def index
    @documents = @documents.ordered.with_attached_files.includes(:sealings, deliveries: :filing_destination)
  end

  def create
    link = PersonalLink.find_active(params[:token])
    return render("self_report_forms/unusable", status: :not_found) unless link

    if link.person.email.present? && Document.visible_to(link.person).exists?
      DocumentAccessMailer.url(link).deliver_later
    end
    render :sent
  end
end
