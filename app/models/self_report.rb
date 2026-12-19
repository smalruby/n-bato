# 本人の届け(長いイベント。日時は submitted_at)。本人専用の URL から届く(docs/adr/0039)。
# 届けただけでは記録は変わらない。認める(SelfReport::Approval)と、住所・氏名の出来事と連絡先になる。
# 中身がすべて空なら「変わりありません」。個人情報の列は暗号化する。
# ログインしていない人が作るので、操作履歴には残さない(届けそのものが記録。認めた・認めないは履歴に残る)。
class SelfReport < ApplicationRecord
  self.audited = false

  # 認めるのを待っている届けの上限(URL が漏れたときに、際限なく積まれないように)
  PENDING_LIMIT = 5
  CERTAINTIES = {"memory" => "記憶", "document" => "書類で確認した"}.freeze
  CONTENT = %i[address name email phone comment].freeze
  STATUSES = {"received" => "届いた", "approved" => "認めた", "rejected" => "認めない"}.freeze

  encrypts :postal_code, :address, :name, :name_kana, :email, :phone, :comment

  belongs_to :personal_link
  belongs_to :person
  has_one :approval, class_name: "SelfReport::Approval", dependent: :restrict_with_error
  has_one :rejection, class_name: "SelfReport::Rejection", dependent: :restrict_with_error

  validates :status, inclusion: {in: STATUSES.keys}
  validates :moved_certainty, inclusion: {in: CERTAINTIES.keys + [""]}
  validates :name, :name_kana, :email, :phone, :postal_code, length: {maximum: 200}
  validates :address, :comment, length: {maximum: 1000}

  scope :received, -> { where(status: "received") }
  scope :ordered, -> { order(Arel.sql("status = 'received' DESC"), submitted_at: :desc, id: :desc) }

  # 役員(きょう在任の任期がある人)は、移った日・変わった日が要る
  def self.date_required?(person) = person.officer_terms.any? { it.serving_on?(Date.current) }

  # 届ける(作る入口)。params: 画面の欄(住所・氏名・連絡先・日付)。unchanged: 「変わりありません」
  def self.submit!(link, params: {}, unchanged: false, at: Time.current)
    raise ArgumentError, "この URL は使えません" if link.revoked?
    raise ArgumentError, "前の届けを確かめているところです。しばらくしてから送ってください" if link.self_reports.received.count >= PENDING_LIMIT

    attrs = unchanged ? {} : attributes_from(params, date_required: date_required?(link.person))
    raise ArgumentError, "変わったことを入れるか、「変わりありません」を押してください" if !unchanged && attrs.values_at(*CONTENT).all?(&:blank?)

    create!(attrs.merge(personal_link: link, person: link.person, submitted_at: at))
  end

  def self.attributes_from(params, date_required:)
    p = params.to_h.symbolize_keys.transform_values { it.to_s.strip }
    attrs = p.slice(:postal_code, :address, :name, :name_kana, :email, :phone, :comment)
    attrs.merge!(moved(p, date_required:)) if attrs[:address].present?
    if attrs[:name].present?
      # 古いふりがなが新しい氏名に残らないように、合わせて入れてもらう
      raise ArgumentError, "新しい氏名のふりがなも入れてください" if attrs[:name_kana].blank?

      on, precision = date_from(p, "changed")
      raise ArgumentError, "氏名が変わった日は、年月日を入れてください" if precision == "month" || (date_required && on.nil?)

      attrs[:changed_on] = on
    end
    attrs
  end

  # 移った日の分かり方: 日まで・年月まで・分からない(確かめた日で記録する)
  def self.moved(p, date_required:)
    on, precision = date_from(p, "moved")
    raise ArgumentError, "移った年と月を入れてください" if on.nil? && date_required

    certainty = p[:moved_certainty].presence_in(CERTAINTIES.keys) || "memory"
    on ? {moved_on: on, moved_precision: precision, moved_certainty: certainty} : {moved_precision: "unknown", moved_certainty: ""}
  end

  def self.date_from(p, prefix)
    year, month, day = %w[year month day].map { p[:"#{prefix}_#{it}"].to_s }
    return nil if [year, month, day].all?(&:empty?)

    Person::AddressChange.parse_date(year:, month:, day:)
  end

  def received? = status == "received"
  def status_label = STATUSES[status]
  def unchanged? = CONTENT.all? { public_send(it).blank? }
  def full_address = [postal_code.presence && "〒#{postal_code}", address.presence].compact.join(" ")
  def certainty_label = CERTAINTIES[moved_certainty]

  def moved_label
    return "分からない" if moved_precision == "unknown"

    on = moved_on&.strftime((moved_precision == "day") ? "%Y/%m/%d" : "%Y/%m")
    [on, certainty_label].compact.join("・")
  end

  # 一覧と知らせに出す、ひとことの中身
  def summary
    return "変わりありません" if unchanged?

    {"住所" => address, "氏名" => name, "メール" => email, "電話" => phone, "ひとこと" => comment}
      .filter_map { |label, value| label if value.present? }.join("・")
  end

  def derived_status
    if approval then "approved"
    elsif rejection then "rejected"
    else "received"
    end
  end
end
