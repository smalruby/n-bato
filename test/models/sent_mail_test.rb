require "test_helper"

# 会員に送ったメール(docs/adr/0040)
class SentMailTest < ActiveSupport::TestCase
  setup do
    Organization.create!(name: "テスト法人", first_fiscal_year: 2023)
    @person = Person.create!(name: "会員　花子", email: "hanako@example.com")
    @user = users(:one)
  end

  def deliver(person = @person, **args)
    SentMail.deliver!(person, purpose: "free", subject: "お知らせ", body: "{氏名} 様", by: @user, **args)
  end

  test "1 人に送り、本文と添付を残す。返事は送った人に届く" do
    mail = deliver(attachments: [{filename: "a.pdf", data: PdfRenderer::Fake::PDF, content_type: "application/pdf"}])
    sent = ActionMailer::Base.deliveries.last
    assert_equal ["hanako@example.com"], sent.to
    assert_equal [@user.email_address], sent.reply_to
    assert_equal ["a.pdf"], sent.attachments.map(&:filename)
    assert_equal "会員　花子 様", mail.body
    assert_equal ["a.pdf"], mail.files.map { it.filename.to_s }
    assert_equal "そのほかの連絡", mail.purpose_label
    assert_not @person.destroy
  end

  test "本人専用の URL は送る文にだけ入り、記録には残さない" do
    mail = deliver(purpose: "self_report", body: "{URL}", link_url: ->(token) { "https://example.com/#{token}" })
    token = mail.personal_link.token
    assert_includes ActionMailer::Base.deliveries.last.body.decoded, token
    assert_equal "{URL}", mail.body
    assert_not_includes AuditChange.where(auditable_type: "SentMail").flat_map(&:fields), "body"
  end

  test "送れないときは、記録しない" do
    before = ActionMailer::Base.deliveries.size
    big = [{filename: "a.pdf", data: "x" * (SentMail::ATTACHMENTS_LIMIT + 1), content_type: "application/pdf"}]
    [{purpose: "x"}, {subject: " "}, {body: " "}, {body: "{URL}"}, {purpose: "self_report"}, {attachments: big}].each do |bad|
      assert_raises(ArgumentError) { deliver(**bad) }
    end
    assert_raises(ArgumentError) { deliver(Person.create!(name: "会員　太郎")) }
    assert_equal before, ActionMailer::Base.deliveries.size
    assert_equal 0, SentMail.count
  end
end
