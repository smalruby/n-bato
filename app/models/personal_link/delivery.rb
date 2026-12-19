# 本人専用の URL をメールで送った(イベント。日時は sent_at)。docs/adr/0039
# 件名とあて先を残す。本文は URL を含むので残さない。メールを送ってから記録する(送れなければ記録しない)。
class PersonalLink::Delivery < ApplicationRecord
  include EventRecord

  URL_MARK = "{URL}".freeze
  NAME_MARK = "{氏名}".freeze

  event_of :sent_at, entry: :deliver!
  encrypts :email

  belongs_to :personal_link
  belongs_to :sender, class_name: "User", optional: true
  validates :email, :subject, presence: true

  def self.default_subject = "住所などの登録内容の確認のお願い(#{Organization.current&.name})"

  def self.default_body
    org = Organization.current
    <<~MAIL
      #{NAME_MARK} 様

      #{org&.name}です。住所・氏名・連絡先の登録内容を確かめています。
      次の、あなた専用のページから届けてください。変わりがなければ「変わりありません」を押すだけです。

      #{URL_MARK}

      このページは、引っ越しなどで内容が変わったときにも使えます。ほかの人には渡さないでください。

      #{org&.name}
    MAIL
  end

  # url: この人の URL(鍵つき)。コントローラーが作って渡す
  def self.deliver!(link, subject:, body:, url:, by:, at: Time.current)
    person = link.person
    email = person.email.to_s.strip
    raise ArgumentError, "#{person.name}さんのメールアドレスがありません" if email.empty?
    raise ArgumentError, "この URL は止めてあります" if link.revoked?
    raise ArgumentError, "件名を書いてください" if subject.to_s.strip.empty?
    raise ArgumentError, "本文に #{URL_MARK} を入れてください(本人専用の URL に置き換わります)" unless body.to_s.include?(URL_MARK)

    text = body.gsub(NAME_MARK) { person.name }.gsub(URL_MARK) { url }
    PersonalLinkMailer.invitation(email:, subject: subject.strip, body: text).deliver_now
    transaction do
      delivery = create!(personal_link: link, sender: by, email:, subject: subject.strip, sent_at: at)
      Audit.final!("#{person.name}さんに、本人専用の URL をメールで送った")
      delivery
    end
  end
end
