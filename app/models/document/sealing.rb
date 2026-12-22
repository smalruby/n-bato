# 書類に押印した(イベント。日付は sealed_on)。書類 × 人。1 枚に複数人が押す書類に合う。#117
# 印の種類(seal_kind)は法人ごとの設定(Organization#settings["seal_kinds"]。無ければ 届出印・認印)。
class Document::Sealing < ApplicationRecord
  include EventRecord

  DEFAULT_SEAL_KINDS = [{"key" => "registered", "label" => "届出印"}, {"key" => "personal", "label" => "認印"}].freeze

  event_of :sealed_on, entry: :record!

  belongs_to :document
  belongs_to :person
  belongs_to :recorder, class_name: "User", optional: true

  def self.seal_kinds = Organization.current.settings.to_h["seal_kinds"].presence || DEFAULT_SEAL_KINDS

  def self.record!(document, person:, seal_kind:, sealed_on: nil, by: nil)
    raise ArgumentError, "印の種類は #{seal_kinds.pluck("label").join("・")} から選んでください" unless seal_kinds.any? { it["key"] == seal_kind }
    raise ArgumentError, "#{person.name}さんは、この書類に押印済みです" if document.sealings.exists?(person_id: person.id)

    transaction do
      sealing = create!(document:, person:, seal_kind:, sealed_on:, recorder: by)
      Audit.final!("書類「#{document.audit_title}」に#{person.name}さんが押印した記録を足した")
      sealing
    end
  end

  def seal_kind_label = self.class.seal_kinds.find { it["key"] == seal_kind }&.fetch("label", nil) || seal_kind
end
