# 本人専用の URL を止めた(イベントを作る)。docs/adr/0039
class PersonalLinks::RevocationsController < ApplicationController
  def create
    link = PersonalLink.find(params[:personal_link_id])
    PersonalLink::Revocation.revoke!(link, by: Current.user)
    redirect_to person_path(link.person, anchor: "self-report"), notice: "URL を止めました(元に戻せない操作です)"
  rescue ArgumentError => e
    redirect_to person_path(link.person, anchor: "self-report"), alert: e.message
  end

  private

  def audit_scope = "people"
end
