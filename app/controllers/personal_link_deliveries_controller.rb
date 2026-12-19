# 本人専用の URL をメールで送る(1 人 1 通)。送った記録はイベント(PersonalLink::Delivery)。docs/adr/0039
class PersonalLinkDeliveriesController < ApplicationController
  def new
    set_recipients
    @subject = PersonalLink::Delivery.default_subject
    @body = PersonalLink::Delivery.default_body
  end

  def create
    people = Person.where(id: Array(params[:person_ids])).ordered.to_a
    return redirect_to(new_personal_link_delivery_path, alert: "送る人を選んでください") if people.empty?

    sent, failed = deliver(people)
    flash[:notice] = "#{sent.size} 人に送りました(元に戻せない操作です)" if sent.any?
    flash[:alert] = failed.join(" / ") if failed.any?
    redirect_to new_personal_link_delivery_path
  end

  private

  # 1 人が送れなくても、ほかの人は送る(送れた人の記録は残す)
  def deliver(people)
    sent = []
    failed = []
    people.each do |person|
      link = PersonalLink.issue!(person)
      PersonalLink::Delivery.deliver!(link, subject: params[:subject], body: params[:body],
        url: new_self_report_form_url(token: link.token), by: Current.user)
      sent << person
    rescue ArgumentError => e
      failed << e.message
    rescue => e
      Rails.logger.error("personal link delivery failed: #{e.class}")
      failed << "#{person.name}さんに送れませんでした(メールの送信でエラー: #{e.class})"
    end
    [sent, failed.uniq]
  end

  # 今年度の会員と、きょう在任の役員
  def set_recipients
    year = FiscalYear.current.year
    people = Person.includes(:memberships, :officer_terms, :person_years, :self_reports, :address_changes, :name_changes, personal_links: %i[deliveries revocation])
    @people = people.to_a.select { |p| p.memberships.any? { it.fiscal_year == year } || p.officer_terms.any? { it.serving_on?(Date.current) } }
      .sort_by { [it.name_kana.to_s, it.name] }
  end

  def audit_scope = "self_reports"
end
