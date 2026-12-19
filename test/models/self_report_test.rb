require "test_helper"

# 本人の届け(docs/adr/0039)
class SelfReportTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @person = Person.create!(name: "会員　花子", address: "テスト市見本町1", email: "hanako@example.com")
    @link = PersonalLink.issue!(@person)
    @user = users(:one)
  end

  def submit(**params) = SelfReport.submit!(@link, params:)

  def approve(report) = SelfReport::Approval.approve!(report, by: @user)

  def officer!
    @person.officer_terms.create!(role: "chair", starts_on: Date.current - 30, ends_on: Date.current + 300)
    @person.officer_terms.reset
  end

  test "URL は 1 人 1 つで、止めると使えず、作り直せる" do
    assert_equal @link, PersonalLink.issue!(@person)
    token = @link.token
    assert_equal @link, PersonalLink.find_active(token)
    assert_nil PersonalLink.find_active("")
    PersonalLink::Revocation.revoke!(@link, by: @user)
    @link.reload
    assert_nil PersonalLink.find_active(token)
    assert_raises(ArgumentError) { PersonalLink::Revocation.revoke!(@link, by: @user) }
    assert_raises(ArgumentError) { submit(address: "テスト市見本町2") }
    assert_not_equal token, PersonalLink.issue!(@person).token
  end

  test "変わりありませんを認めると、確かめた日が残る" do
    report = SelfReport.submit!(@link, unchanged: true)
    assert_equal "変わりありません", report.summary
    assert_nil @person.reload.confirmed_on
    approve(report)
    assert_equal Date.current, @person.reload.confirmed_on
    assert_empty @person.address_changes
    assert_equal "認めた", report.status_label
    assert_empty ModelVerification.self_report_mismatches
  end

  test "住所・氏名・連絡先を認めると記録になる" do
    report = submit(postal_code: "000-0000", address: "テスト市見本町2", moved_year: "2026", moved_month: "4",
      moved_certainty: "document", name: "山田　花子", name_kana: "やまだはなこ", email: "new@example.com", phone: "000-0000-0001", comment: "よろしく")
    assert_equal "2026/04・書類で確認した", report.moved_label
    assert_equal "住所・氏名・メール・電話・ひとこと", report.summary
    assert_equal "テスト市見本町1", @person.address
    approve(report)
    person = Person.find(@person.id)
    assert_equal "〒000-0000 テスト市見本町2", person.address
    assert_equal "month", person.latest_address_change.date_precision
    assert_equal "山田　花子", person.name
    assert_equal "unknown", person.latest_name_change.date_precision
    assert_equal ["new@example.com", "000-0000-0001"], [person.email, person.phone]
  end

  test "移った日が分からなければ、届いた日を確かめた日にする" do
    report = submit(address: "テスト市見本町2")
    assert_equal "分からない", report.moved_label
    approve(report)
    change = Person.find(@person.id).latest_address_change
    assert_equal Date.current, change.moved_on
    assert_includes change.date_label, "移った日は不明"
  end

  test "いまと同じ内容は、出来事を足さない" do
    approve(submit(address: "テスト市見本町1", name: "会員　花子", name_kana: "かいいんはなこ", email: "hanako@example.com"))
    assert_empty @person.address_changes.reload
    assert_empty @person.name_changes.reload
  end

  test "記録してある変更より前の日の住所は認めない" do
    Person::AddressChange.record!(@person, address: "テスト市見本町3", moved_on: Date.current - 10)
    report = submit(address: "テスト市見本町2", moved_year: "2020", moved_month: "1", moved_day: "5")
    assert_equal "2020/01/05・記憶", report.moved_label
    assert_raises(ArgumentError) { approve(report) }
    assert report.reload.received?
  end

  test "役員は移った日と氏名の変わった日が要る" do
    officer!
    assert_raises(ArgumentError) { submit(address: "テスト市見本町2") }
    assert_raises(ArgumentError) { submit(name: "山田　花子", name_kana: "やまだはなこ") }
    approve(submit(name: "山田　花子", name_kana: "やまだはなこ", changed_year: "2026", changed_month: "4", changed_day: "1"))
    assert_equal Date.new(2026, 4, 1), Person.find(@person.id).latest_name_change.changed_on
  end

  test "空の届け・多すぎる届け・無い日付・長すぎる文は受けない" do
    assert_raises(ArgumentError) { submit(address: " ") }
    assert_raises(ArgumentError) { submit(address: "テスト市見本町2", moved_year: "2026", moved_month: "13") }
    assert_raises(ActiveRecord::RecordInvalid) { submit(comment: "あ" * 1001) }
    SelfReport::PENDING_LIMIT.times { SelfReport.submit!(@link, unchanged: true) }
    assert_raises(ArgumentError) { SelfReport.submit!(@link, unchanged: true) }
  end

  test "認めないには理由が要り、決めたものは決め直せない" do
    report = SelfReport.submit!(@link, unchanged: true)
    assert_raises(ArgumentError) { SelfReport::Rejection.reject!(report, reason: " ", by: @user) }
    SelfReport::Rejection.reject!(report, reason: "本人ではない", by: @user)
    assert_equal "rejected", report.reload.derived_status
    assert_raises(ArgumentError) { SelfReport::Rejection.reject!(report, reason: "もう一度", by: @user) }
    assert_raises(ArgumentError) { approve(report) }
    report.update_column(:status, "received")
    assert_equal 1, ModelVerification.self_report_mismatches.size
  end

  test "メールを送ると記録が残り、本文の印が置き換わる" do
    ensure_org = Organization.first || Organization.create!(name: "テスト法人", first_fiscal_year: 2023)
    body = PersonalLink::Delivery.default_body
    assert_includes PersonalLink::Delivery.default_subject, ensure_org.name
    delivery = PersonalLink::Delivery.deliver!(@link, subject: "確認", body:, url: "https://example.com/u", by: @user)
    mail = ActionMailer::Base.deliveries.last
    assert_equal ["hanako@example.com"], mail.to
    assert_includes mail.body.decoded, "会員　花子 様"
    assert_includes mail.body.decoded, "https://example.com/u"
    assert_equal "hanako@example.com", delivery.email
  end

  test "送れないときは、記録しない" do
    args = {subject: "確認", body: "{URL}", url: "u", by: @user}
    assert_no_emails do
      assert_raises(ArgumentError) { PersonalLink::Delivery.deliver!(@link, **args, subject: " ") }
      assert_raises(ArgumentError) { PersonalLink::Delivery.deliver!(@link, **args, body: "URL なし") }
      nobody = PersonalLink.issue!(Person.create!(name: "会員　太郎"))
      assert_raises(ArgumentError) { PersonalLink::Delivery.deliver!(nobody, **args) }
      PersonalLink::Revocation.revoke!(@link, by: @user)
      assert_raises(ArgumentError) { PersonalLink::Delivery.deliver!(@link.reload, **args) }
    end
    assert_equal 0, PersonalLink::Delivery.count
  end

  test "氏名にはふりがなが要り、変わった日は年月日で入れる" do
    assert_raises(ArgumentError) { submit(name: "山田　花子") }
    assert_raises(ArgumentError) { submit(name: "山田　花子", name_kana: "やまだはなこ", changed_year: "2026", changed_month: "4") }
  end

  test "URL の鍵は操作履歴に残さない" do
    fields = AuditChange.where(auditable_type: "PersonalLink").flat_map(&:fields)
    assert_includes fields, "person_id"
    assert_not_includes fields, "token"
    assert_not_includes fields, "token_digest"
  end

  test "届けの欄はログで伏せる" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("report" => {"address" => "テスト市"}, "token" => "x", "annual_report" => {"title" => "a"})
    assert_equal ["[FILTERED]", "[FILTERED]", "a"], [filtered["report"]["address"], filtered["token"], filtered["annual_report"]["title"]]
  end

  test "届けのある人は消せない" do
    assert_not @person.destroy
    assert Person.exists?(@person.id)
  end
end
