# 本人専用の URL を作る(人の画面から)。止めるは PersonalLinks::RevocationsController。docs/adr/0039
class PersonalLinksController < ApplicationController
  def create
    person = Person.find(params[:person_id])
    PersonalLink.issue!(person)
    redirect_to person_path(person, anchor: "self-report"), notice: "本人専用の URL を作りました"
  end

  private

  def audit_scope = "people"
end
