# 本人専用の URL の案内(docs/adr/0039)。本文は画面で直した文をそのまま送る(テキストだけ)。
class PersonalLinkMailer < ApplicationMailer
  def invitation(email:, subject:, body:)
    @body = body
    mail to: email, subject: subject
  end
end
