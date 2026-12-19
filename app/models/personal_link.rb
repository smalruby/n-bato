# 本人専用の URL(リソース)。ログインせずに、住所などの変更を届けるために使う(デザインシステム「本人の届け」、docs/adr/0039)。
# 何度でも使える。止めるのは PersonalLink::Revocation(消さない)。
# 鍵(token)は、もう一度送れるように暗号化して持ち、探すときは SHA-256 で引く。
class PersonalLink < ApplicationRecord
  encrypts :token
  self.audit_secrets = %w[token token_digest]

  belongs_to :person
  has_one :revocation, class_name: "PersonalLink::Revocation", dependent: :restrict_with_error
  has_many :deliveries, -> { order(:sent_at, :id) }, class_name: "PersonalLink::Delivery", dependent: :restrict_with_error
  has_many :self_reports, dependent: :restrict_with_error

  scope :active, -> { where.not(id: PersonalLink::Revocation.select(:personal_link_id)) }

  def self.digest(token) = Digest::SHA256.hexdigest(token.to_s)

  # 使える URL(止めていないもの)。無ければ作る
  def self.issue!(person)
    active.find_by(person_id: person.id) || begin
      token = SecureRandom.urlsafe_base64(32)
      link = create!(person:, token:, token_digest: digest(token))
      # 届けが来たあとに「元に戻す」で消せないように(要らなければ止める)
      Audit.final!("#{person.name}さんの本人専用の URL を作った")
      link
    end
  end

  def self.find_active(token)
    token.present? ? active.find_by(token_digest: digest(token)) : nil
  end

  def revoked? = revocation.present?
end
