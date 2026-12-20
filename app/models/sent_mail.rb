# 会員に送ったメール(イベント。日時は sent_at)。元に戻せない。docs/adr/0040
# 1 人 1 通。件名・あて先・本文・添付を残す。本文の {URL}(本人専用の URL。鍵を含む)は置き換える前の形で残す。
# メールを送ってから記録する(送れなければ記録しない)。
class SentMail < ApplicationRecord
  include EventRecord

  URL_MARK = "{URL}".freeze
  NAME_MARK = "{氏名}".freeze
  PURPOSES = {"welcome" => "入会のお知らせ", "withdrawal" => "退会届のお願い", "consent" => "書面決議の同意のお願い",
              "self_report" => "登録内容の確認", "free" => "そのほかの連絡"}.freeze
  # 添付の合計の上限(受け取る側と SES の上限に余裕を持たせる)
  ATTACHMENTS_LIMIT = 7.megabytes

  event_of :sent_at, entry: :deliver!
  encrypts :email, :body
  self.audit_secrets = %w[body]

  belongs_to :person
  belongs_to :sender, class_name: "User", optional: true
  belongs_to :personal_link, optional: true
  belongs_to :resolution, class_name: "::Resolution", optional: true
  has_many_attached :files

  validates :purpose, inclusion: {in: PURPOSES.keys}
  validates :email, :subject, presence: true

  scope :ordered, -> { order(sent_at: :desc, id: :desc) }

  def purpose_label = PURPOSES[purpose]

  # 送る(作る入口)。attachments: [{filename:, data:, content_type:}]。
  # link_url: 本人専用の URL を作る手順(鍵を受けて URL を返す)。用件「登録内容の確認」で使う
  def self.deliver!(person, purpose:, subject:, body:, by:, attachments: [], resolution: nil, link_url: nil, at: Time.current)
    email = person.email.to_s.strip
    subject = subject.to_s.strip
    body = body.to_s
    check!(person, purpose:, email:, subject:, body:, attachments:)

    link = PersonalLink.issue!(person) if purpose == "self_report"
    text = body.gsub(NAME_MARK) { person.name }
    delivered = link ? text.gsub(URL_MARK) { link_url.call(link.token) } : text
    SentMailMailer.notice(email:, subject:, body: delivered, reply_to: by.email_address, attachments:).deliver_now
    transaction do
      mail = new(person:, purpose:, email:, subject:, body: text, sender: by, personal_link: link, resolution:, sent_at: at)
      attachments.each { mail.files.attach(io: StringIO.new(it[:data]), filename: it[:filename], content_type: it[:content_type]) }
      mail.save!
      Audit.final!("#{person.name}さんにメールを送った(#{mail.purpose_label})")
      mail
    end
  end

  def self.check!(person, purpose:, email:, subject:, body:, attachments:)
    raise ArgumentError, "用件を選んでください" unless PURPOSES.key?(purpose)
    raise ArgumentError, "#{person.name}さんのメールアドレスがありません" if email.empty?
    raise ArgumentError, "件名を書いてください" if subject.empty?
    raise ArgumentError, "本文を書いてください" if body.strip.empty?
    if purpose == "self_report"
      raise ArgumentError, "本文に #{URL_MARK} を入れてください(本人専用の URL に置き換わります)" unless body.include?(URL_MARK)
    elsif body.include?(URL_MARK)
      raise ArgumentError, "#{URL_MARK} が使えるのは、用件「#{PURPOSES["self_report"]}」だけです"
    end
    raise ArgumentError, "添付が大きすぎます(合わせて 7MB まで)" if attachments.sum { it[:data].bytesize } > ATTACHMENTS_LIMIT
  end
  private_class_method :check!
end
