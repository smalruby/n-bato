require "test_helper"

# 「メール」の画面と添付する書類
class SentMailPagesTest < ActionDispatch::IntegrationTest
  setup do
    ensure_organization
    @person = Person.create!(name: "会員　花子", email: "hanako@example.com")
    @person.memberships.create!(fiscal_year: FiscalYear.current.year, kind: "regular")
    PdfRenderer::Fake.reset!
    sign_in
  end

  def send_mail(**mail) = post(sent_mails_path, params: {mail: {purpose: "free", person_ids: [@person.id], subject: "件名", body: "本文"}.merge(mail)})

  def upload(data, name)
    file = Tempfile.new(["x", File.extname(name)], binmode: true)
    file.write(data)
    file.close
    Rack::Test::UploadedFile.new(file.path, "application/octet-stream", original_filename: name)
  end

  test "書いて送り、一覧と中身を見る" do
    get sent_mails_path
    assert_match "まだありません", response.body
    get new_sent_mail_path(person_ids: [@person.id])
    assert_select "input[type=checkbox][checked]#person-#{@person.id}"
    send_mail
    assert_redirected_to sent_mails_path
    mail = SentMail.sole
    get sent_mails_path
    assert_match "件名", response.body
    get sent_mail_path(mail)
    assert_match "hanako@example.com", response.body
  end

  test "送る人が無い・送れない人がいるとき" do
    nobody = Person.create!(name: "会員　太郎")
    send_mail(person_ids: [])
    assert_match "送る人を選んでください", flash[:alert]
    send_mail(person_ids: [nobody.id])
    assert_match "メールアドレスがありません", flash[:alert]
    send_mail(person_ids: [@person.id, nobody.id])
    assert_match "1 人に送りました", flash[:notice]
  end

  test "メールの送信でエラーになったら、記録せずに知らせる" do
    original = SentMailMailer.method(:notice)
    SentMailMailer.define_singleton_method(:notice) { |**| raise IOError }
    begin
      send_mail
    ensure
      SentMailMailer.define_singleton_method(:notice, original)
    end
    assert_match "送れませんでした", flash[:alert]
    assert_equal 0, SentMail.count
  end

  test "添付する書類を登録して、添えて送り、消しても送った記録は残る" do
    post mail_assets_path, params: {file: upload("%PDF-1.4 test", "案内.pdf")}
    post mail_assets_path, params: {name: "写真", file: upload("\x89PNG\r\n\x1a\n".b + "0" * 20, "p.png")}
    assert_match "<img", PdfRenderer::Fake.last_html
    post mail_assets_path, params: {file: upload("hello", "a.pdf")}
    assert_match "PDF と画像", flash[:alert]
    post mail_assets_path
    assert_match "ファイルを選んでください", flash[:alert]
    post mail_assets_path, params: {file: upload("%PDF-" + "0" * MailAsset::SIZE_LIMIT, "big.pdf")}
    assert_match "大きすぎます", flash[:alert]
    assert_equal 2, MailAsset.count

    asset = MailAsset.find_by!(name: "案内")
    get mail_assets_path
    assert_match "案内.pdf", response.body
    get mail_asset_file_path(asset)
    assert_equal "application/pdf", response.media_type
    send_mail(asset_ids: [asset.id])
    mail = SentMail.sole
    delete mail_asset_path(asset)
    assert_redirected_to mail_assets_path
    get sent_mail_file_path(mail, mail.files.first)
    assert_response :success
  end

  test "決議の画面から、まだの人に提案書を添えて送る。送った決議は消せない" do
    resolution = ::Resolution.create!(body: "general_meeting", voting_method: "written", title: "第1号の決議", proposed_on: Date.current, proposer: @person)
    get resolution_path(resolution)
    assert_select "a", text: /まだの 1 人にメールを書く/
    get new_sent_mail_path(purpose: "consent", resolution_id: resolution.id)
    assert_match "提案書.pdf", response.body
    assert_select "input[type=checkbox][checked]#person-#{@person.id}"
    send_mail(purpose: "consent", resolution_id: resolution.id)
    assert_equal ["提案書.pdf"], SentMail.sole.files.map { it.filename.to_s }
    assert_match "提案書", PdfRenderer::Fake.last_html
    get sent_mail_path(SentMail.sole)
    assert_match "第1号の決議", response.body
    get resolution_path(resolution)
    assert_match "送ったメールが 1 通あります", response.body
    delete resolution_path(resolution)
    assert ::Resolution.exists?(resolution.id)
  end

  test "入会申込と退会と登録内容の確認の下書き" do
    application = MemberApplication.create!(applied_on: Date.current, name: "会員　花子", email: "hanako@example.com")
    application.update!(status: "approved", person: @person, joined_on: Date.current, fiscal_year: FiscalYear.current.year)
    get member_application_path(application)
    assert_match "入会のお知らせのメールを書く", response.body
    get new_sent_mail_path(purpose: "welcome", member_application_id: application.id)
    assert_match "正会員の入会について", response.body
    send_mail(purpose: "welcome", member_application_id: application.id)
    get member_application_path(application)
    assert_match "に送りました", response.body
    get new_sent_mail_path(purpose: "withdrawal")
    assert_match "退会届", response.body
    get new_sent_mail_path(purpose: "self_report")
    assert_match "{URL}", response.body
    send_mail(purpose: "self_report", body: "{URL}")
    assert_includes ActionMailer::Base.deliveries.last.body.decoded, "/todoke/new?token="
    get new_sent_mail_path(purpose: "self_report")
    assert_response :success
  end

  test "もとになる申込・決議の無い用件は、そのほかになる。入会のお知らせは本人にだけ送る" do
    %w[consent welcome].each do |purpose|
      get new_sent_mail_path(purpose:)
      assert_response :success
      assert_select "input[name='mail[purpose]'][value=free]"
    end
    application = MemberApplication.create!(applied_on: Date.current, name: "会員　太郎")
    application.update!(status: "approved", person: Person.create!(name: "会員　太郎", email: "taro@example.com"), joined_on: Date.current)
    send_mail(purpose: "welcome", member_application_id: application.id)
    assert_match "送る人を選んでください", flash[:alert]
    assert_equal 0, SentMail.count
  end

  test "監査の役割は見るだけ" do
    users(:one).update!(roles: %w[clerk auditor], role: "auditor")
    get new_sent_mail_path
    assert_select "button[data-confirm-twice-target]", false
    send_mail
    assert_equal 0, SentMail.count
  end
end
