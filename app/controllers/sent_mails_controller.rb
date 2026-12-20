# 会員への連絡メール: 送ったものの一覧、書いて送る(1 人 1 通)。デザインシステム「メール」、docs/adr/0040
class SentMailsController < ApplicationController
  def index
    @mails = SentMail.ordered.with_attached_files.includes(:sender, person: %i[address_changes name_changes])
  end

  def show
    @mail = SentMail.find(params[:id])
  end

  def new
    @draft = draft(params)
    @assets = MailAsset.ordered
  end

  def create
    mail = params.fetch(:mail, {})
    draft = draft(mail)
    people = Person.where(id: Array(mail[:person_ids])).ordered.to_a.select { draft.allowed?(it) }
    back = new_sent_mail_path(purpose: draft.purpose, resolution_id: draft.resolution&.id, member_application_id: draft.application&.id)
    return redirect_to(back, alert: "送る人を選んでください") if people.empty?

    sent, failed = deliver(people, draft, mail)
    flash[:alert] = failed.join(" / ") if failed.any?
    return redirect_to(back) if sent.empty?

    redirect_to sent_mails_path, notice: "#{sent.size} 人に送りました(元に戻せない操作です)"
  end

  private

  def draft(source)
    SentMail::Draft.new(purpose: source[:purpose], person_ids: source[:person_ids],
      resolution: source[:resolution_id].present? ? ::Resolution.find(source[:resolution_id]) : nil,
      application: source[:member_application_id].present? ? MemberApplication.find(source[:member_application_id]) : nil)
  end

  # 1 人が送れなくても、ほかの人は送る(送れた人の記録は残す)
  def deliver(people, draft, mail)
    attachments = attachments_for(draft, Array(mail[:asset_ids]))
    sent = []
    failed = []
    people.each do |person|
      sent << SentMail.deliver!(person, purpose: draft.purpose, subject: mail[:subject], body: mail[:body], by: Current.user,
        attachments:, resolution: draft.resolution, link_url: ->(token) { new_self_report_form_url(token:) })
    rescue ArgumentError => e
      failed << e.message
    rescue => e
      Rails.logger.error("mail delivery failed: #{e.class}")
      failed << "#{person.name}さんに送れませんでした(メールの送信でエラー: #{e.class})"
    end
    [sent, failed.uniq]
  end

  # 添付: 決議の提案書(n-bato が作る)と、登録してある書類
  def attachments_for(draft, asset_ids)
    list = []
    list << {filename: "提案書.pdf", data: proposal_pdf(draft.resolution), content_type: "application/pdf"} if draft.purpose == "consent" && draft.resolution
    list + MailAsset.where(id: asset_ids).ordered.map { {filename: it.filename, data: it.file.download, content_type: "application/pdf"} }
  end

  def proposal_pdf(resolution)
    @resolution = resolution
    @doc = "proposal"
    @title = ResolutionsController::DOCUMENTS[@doc]
    @organization = Organization.current
    @pdf = true
    PdfRenderer.render(render_to_string("resolutions/document", layout: "print", formats: [:html]))
  end

  def audit_scope = "sent_mails"
end
