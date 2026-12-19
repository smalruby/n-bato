# 本人の届けを認めた(イベント。日時は approved_at)。元に戻せない操作。docs/adr/0039
# 住所・氏名は出来事(Person::AddressChange・Person::NameChange)にし、メール・電話は今年度の記録に入れる。
# いまと同じ内容は何もしない(「変わりありません」は、認めた記録そのものが確かめた日になる)。
class SelfReport::Approval < ApplicationRecord
  include EventRecord

  event_of :approved_at, entry: :approve!

  belongs_to :self_report
  belongs_to :approver, class_name: "User", optional: true

  def self.approve!(report, by:, at: Time.current)
    raise ArgumentError, "届いた届けではありません" unless report.received?

    person = report.person
    transaction do
      change_address!(person, report, by:)
      change_name!(person, report, by:)
      change_contacts!(person, report)
      approval = create!(self_report: report, approver: by, approved_at: at)
      report.update!(status: "approved")
      Audit.final!("#{person.name}さんの届けを認めた(#{report.summary})")
      approval
    end
  end

  def self.change_address!(person, report, by:)
    address = report.full_address
    return if report.address.blank? || address == person.address

    unknown = report.moved_precision == "unknown"
    on = unknown ? report.submitted_at.to_date : report.moved_on
    latest = person.latest_address_change
    if latest && on < latest.moved_on
      raise ArgumentError, "届けの移った日が、記録してある住所の変更(#{latest.date_label})より前です。人の画面で確かめて、手で記録してから、この届けは認めないでください"
    end

    Person::AddressChange.record!(person, address:, moved_on: on, date_precision: report.moved_precision, by:,
      note: ["本人の届け", report.certainty_label].compact.join("・"))
  end

  def self.change_name!(person, report, by:)
    return if report.name.blank? || report.name == person.name

    Person::NameChange.record!(person, name: report.name, name_kana: report.name_kana, by:, note: "本人の届け",
      changed_on: report.changed_on || report.submitted_at.to_date, date_precision: report.changed_on ? "day" : "unknown")
  end

  def self.change_contacts!(person, report)
    values = {email: report.email, phone: report.phone}.compact_blank
    return if values.empty?

    record = person.year_record!(FiscalYear.current.year)
    record.update!(values)
  end
  private_class_method :change_address!, :change_name!, :change_contacts!
end
