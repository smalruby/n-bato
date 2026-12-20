# 会員への連絡メール(1 人 1 通。本文は画面で確かめた文)。返事は送った人に届く(見直し第24回)。
class SentMailMailer < ApplicationMailer
  def notice(email:, subject:, body:, reply_to:, attachments: [])
    attachments.each { self.attachments[it[:filename]] = {mime_type: it[:content_type], content: it[:data]} }
    @body = body
    mail to: email, subject:, reply_to:
  end
end
