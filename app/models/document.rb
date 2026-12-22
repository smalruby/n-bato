# 書類の台帳(リソース。#117)。押印して出した書類の控えと、法人の大事な書類(通知書・決定通知など)を 1 か所で持つ。
# 押印は Document::Sealing、提出は Document::Delivery、閲覧の記録は Document::View(どれもイベント。消さない)。
# 種類の一覧は法人ごとの設定(Organization#settings["document_kinds"])。無ければ DEFAULT_KINDS。
# 機密(confidential)の書類は、値を列に持たず、ファイルと「ありか」だけにする。画面に出しっぱなしにせず、開くたびに記録を残す。
class Document < ApplicationRecord
  DEFAULT_KINDS = [
    {"key" => "sealed", "label" => "押印した書類"},
    {"key" => "notice", "label" => "通知書・決定通知"},
    {"key" => "application", "label" => "申請書の控え"},
    {"key" => "certificate", "label" => "認証書・証明書"},
    {"key" => "other", "label" => "そのほか"}
  ].freeze

  has_many_attached :files
  belongs_to :registration_filing, optional: true
  has_many :sealings, -> { order(:id) }, class_name: "Document::Sealing", dependent: :restrict_with_error
  has_many :delivery_items, class_name: "Document::DeliveryItem", dependent: :restrict_with_error
  has_many :deliveries, through: :delivery_items
  has_many :views, class_name: "Document::View", dependent: :restrict_with_error

  validates :title, presence: true
  validate :kind_is_known

  scope :ordered, -> { order(Arel.sql("COALESCE(issued_on, DATE(created_at)) DESC"), id: :desc) }
  scope :of_kind, ->(kind) { kind.present? ? where(kind:) : all }

  def self.kinds = Organization.current.settings.to_h["document_kinds"].presence || DEFAULT_KINDS
  def self.kind_label(key) = kinds.find { it["key"] == key }&.fetch("label", nil) || key

  def kind_label = self.class.kind_label(kind)
  def sealed? = sealings.exists?

  # その人が押した書類(押印者が見られる範囲。同じ提出に入れた添付は、deliveries から見る)
  def self.sealed_by(person) = where(id: Document::Sealing.where(person_id: person.id).select(:document_id))

  # 押印者に見せてよい書類: 本人が押した書類と、同じ提出に入れた書類
  def self.visible_to(person)
    own = sealed_by(person)
    batch = Document::DeliveryItem.where(delivery_id: Document::DeliveryItem.where(document_id: own.select(:id)).select(:delivery_id)).select(:document_id)
    where(id: own.select(:id)).or(where(id: batch)).where(confidential: false)
  end

  private

  def kind_is_known
    errors.add(:kind, "は一覧にない種類です") unless self.class.kinds.any? { it["key"] == kind }
  end
end
