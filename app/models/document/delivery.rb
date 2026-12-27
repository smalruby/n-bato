# 書類を出した(イベント。日付は delivered_on)。#117
# 1 回の提出に、押印した書類も押印していない添付書類も入れる(Document::DeliveryItem)。登記の申請があれば関連づけ、受付・補正・完了は申請の記録から見る。
class Document::Delivery < ApplicationRecord
  include EventRecord

  event_of :delivered_on, entry: :record!

  belongs_to :filing_destination, optional: true
  belongs_to :registration_filing, optional: true
  belongs_to :recorder, class_name: "User", optional: true
  has_many :items, class_name: "Document::DeliveryItem", dependent: :restrict_with_error
  has_many :documents, through: :items

  def self.record!(documents:, delivered_on:, filing_destination: nil, destination_name: "", delivery_method: "", receipt_number: "", registration_filing: nil, by: nil)
    raise ArgumentError, "出した書類を選んでください" if documents.empty?
    raise ArgumentError, "出した日を入れてください" if delivered_on.blank?
    raise ArgumentError, "出した先を選ぶか、書いてください" if filing_destination.nil? && destination_name.to_s.strip.empty?

    transaction do
      delivery = create!(filing_destination:, destination_name: destination_name.to_s.strip, delivery_method: delivery_method.to_s.strip,
        receipt_number: receipt_number.to_s.strip, registration_filing:, recorder: by, delivered_on:)
      documents.each { delivery.items.create!(document: it) }
      Audit.final!("書類 #{documents.size} 件を出した記録を足した(#{delivery.destination_label})")
      delivery
    end
  end

  def destination_label = destination_name.presence || filing_destination&.name.presence || "(出した先が未設定)"
end
