require "test_helper"

# 書類の台帳の画面と、押印した人が見るページ(#117、docs/adr/0041)
class DocumentsTest < ActionDispatch::IntegrationTest
  setup do
    ensure_organization
    @person = Person.create!(name: "会員　花子", email: "hanako@example.com")
    @other = Person.create!(name: "会員　次郎", email: "jiro@example.com")
    @link = PersonalLink.issue!(@person)
    @doc = register("議事録の控え", kind: "sealed", purpose: "見本の目的")
    Document::Sealing.record!(@doc, person: @person, seal_kind: "registered", sealed_on: Date.new(2026, 12, 1))
  end

  def png(name = "page.png") = Rack::Test::UploadedFile.new(file_fixture("receipt.png"), "image/png", original_filename: name)
  def register(title, uploads: [png], **attributes) = Document.register!({kind: "other", title:}.merge(attributes), uploads:, by: users(:one))
  def token = @link.generate_token_for(:documents)

  test "登録して、一覧・中身・ファイルを見る" do
    sign_in
    get new_document_path(kind: "notice")
    assert_select "select[name='document[kind]'] option[selected][value=notice]"
    post documents_path, params: {document: {kind: "notice", title: "決定通知書", issuer: "見本市", original_document_id: @doc.id}, files: [png("1.png"), png("2.png")]}
    notice = Document.find_by!(title: "決定通知書")
    assert_redirected_to document_path(notice)
    assert_equal 2, notice.files.size
    Document::Delivery.record!(documents: [@doc, notice], delivered_on: Date.new(2026, 12, 2), destination_name: "見本の窓口", receipt_number: "第1号")

    get documents_path
    assert_match "議事録の控え", response.body
    get documents_path(kind: "notice", q: "見本市")
    assert_match "決定通知書", response.body
    assert_no_match "議事録の控え", response.body
    get documents_path(q: "無い言葉")
    assert_match "当てはまる書類はありません", response.body

    get document_path(notice)
    assert_select ".nb-doc-pages img", 2
    assert_match "第1号", response.body
    get document_path(@doc)
    assert_match "この書類を受けたもの", response.body
    get person_path(@person)
    assert_select "#sealed-documents a", text: "議事録の控え"
    get document_file_path(notice, notice.files.first)
    assert_equal "image/png", response.media_type
    assert_equal 0, Document::View.count # 機密でない書類を事務の人が開いても、記録しない
  end

  test "登録できないファイルのときは、書類も残さない" do
    sign_in
    bad = Rack::Test::UploadedFile.new(StringIO.new("<html></html>"), "image/png", original_filename: "x.png")
    assert_no_difference("Document.count") do
      post documents_path, params: {document: {kind: "other", title: "だめな書類"}, files: [bad]}
      assert_response :unprocessable_content
      assert_match "登録できません", response.body
      post documents_path, params: {document: {kind: "other", title: ""}}
      assert_response :unprocessable_content
    end
    huge = Struct.new(:original_filename, :read).new("big.pdf", "%PDF-" + "0" * Document::FILE_SIZE_LIMIT)
    assert_raises(ArgumentError) { Document.check_files!([huge]) }
  end

  test "ファイルを足す" do
    sign_in
    post document_files_path(@doc), params: {files: [png("2.png")]}
    assert_equal 2, @doc.reload.files.size
    post document_files_path(@doc)
    assert_match "ファイルを選んでください", flash[:alert]
  end

  test "欄は自動で保存し、だめな値は知らせる" do
    sign_in
    patch document_path(@doc), params: {document: {usage: "登記の申請"}}, as: :json
    assert_response :success
    assert_equal "登記の申請", @doc.reload.usage
    assert_equal "書類「議事録の控え」を直した", AuditOperation.last.label
    patch document_path(@doc), params: {document: {title: ""}}, as: :json
    assert_response :unprocessable_content
    patch document_path(@doc), params: {document: {usage: "別の使い道"}}
    assert_redirected_to document_path(@doc)
  end

  test "記録の無い書類だけ消せる" do
    sign_in
    free = register("間違えた書類")
    get document_path(free)
    assert_confirm_twice document_path(free), "もう一度押すと消します(元に戻せません)"
    delete document_path(free)
    assert_redirected_to documents_path
    assert_not Document.exists?(free.id)
    delete document_path(@doc)
    assert_redirected_to document_path(@doc)
    assert_match "消せません", flash[:alert]
  end

  test "機密の書類は中身を並べず、開くと記録が残り、監査の役割では開けない" do
    secret = register("番号の通知書", confidential: true)
    file = document_file_path(secret, secret.files.first)
    sign_in
    get document_path(secret)
    assert_select ".nb-doc-pages", 0
    get file
    assert_response :success
    assert_equal users(:one), secret.views.sole.viewer
    get document_path(secret)
    assert_match "この画面", response.body

    users(:one).update!(role: "auditor")
    get file
    assert_redirected_to document_path(secret)
    get document_path(secret)
    assert_select "a[href='#{file}']", 0
    get documents_path
    assert_select "a[href^='#{new_document_path}']", 0
    assert_equal 1, secret.views.count
  end

  test "手続きの画面に、前回の控えを出す" do
    register("前の年の申請書", kind: "application", procedure_kind: "annual_report", fiscal_year: 2024)
    run = ProcedureRun.start!(kind: "annual_report", period: 2025)
    sign_in
    get procedure_path(run)
    assert_match "前回の控え", response.body
    assert_match "前の年の申請書", response.body
  end

  test "ログインしていなければ、台帳は見られない" do
    [documents_path, document_path(@doc), document_file_path(@doc, @doc.files.first)].each do |path|
      get path
      assert_redirected_to new_session_path
    end
  end

  test "本人が頼むと、登録済みのメールに URL が届き、押した書類を見られる" do
    get new_self_report_form_path(token: @link.token)
    assert_match "書類を見る URL を送る", response.body
    assert_no_match "議事録の控え", response.body # 本人専用の URL だけでは、書類の名前も出さない
    perform_enqueued_jobs { post sealed_documents_path, params: {token: @link.token} }
    assert_match "メールを確かめてください", response.body
    mail = ActionMailer::Base.deliveries.last
    assert_equal ["hanako@example.com"], mail.to
    url = URI(mail.body.to_s[%r{http://\S+}])

    attachment = register("定款の写し")
    Document::Delivery.record!(documents: [@doc, attachment], delivered_on: Date.new(2026, 12, 2), destination_name: "見本の窓口", receipt_number: "第1号")
    get url.request_uri
    assert_response :success
    assert_equal "no-referrer", response.headers["Referrer-Policy"]
    ["議事録の控え", "届出印", "見本の目的", "見本の窓口", "第1号", "定款の写し", "なし(一緒に出した添付)"].each { assert_match it, response.body }

    assert_difference("Document::View.count", 1) { get css_select("a.nb-todoke-btn").first["href"] }
    assert_response :success
    assert_equal "image/png", response.media_type
    assert_equal "no-store", response.headers["Cache-Control"]
    view = Document::View.last
    assert_equal [@person, @link], [view.person, view.personal_link]
    sign_in
    get document_path(view.document)
    assert_match "本人のページ", response.body
  end

  test "押した書類が無い人・メールの無い人には送らない" do
    other = PersonalLink.issue!(@other)
    get new_self_report_form_path(token: other.token)
    assert_no_match "押印した書類", response.body
    @person.person_years.sole.update!(email: "")
    get new_self_report_form_path(token: @link.token)
    assert_match "メールアドレスの登録がない", response.body
    assert_no_enqueued_emails do
      post sealed_documents_path, params: {token: other.token}
      post sealed_documents_path, params: {token: @link.token}
    end
    post sealed_documents_path, params: {token: "x"}
    assert_response :not_found
  end

  test "ほかの人の書類と機密の書類は、番号を変えても開けない" do
    theirs = register("ほかの人の書類", kind: "sealed")
    Document::Sealing.record!(theirs, person: @other, seal_kind: "personal")
    secret = register("機密の書類", confidential: true)
    Document::Sealing.record!(secret, person: @person, seal_kind: "personal")
    [theirs, secret].each do |doc|
      get sealed_document_file_path(doc, doc.files.first, token:)
      assert_response :not_found
    end
    # 自分の書類の番号に、ほかの書類のファイルの番号を組み合わせても開けない
    get sealed_document_file_path(@doc, theirs.files.first, token:)
    assert_response :not_found
    assert_equal 0, Document::View.count
  end

  test "本人専用の URL の鍵そのもの・期限切れ・止めた URL では見られない" do
    sent = token
    file = @doc.files.first
    get sealed_documents_path(token: @link.token)
    assert_response :not_found
    travel 31.minutes do
      get sealed_document_file_path(@doc, file, token: sent)
      assert_response :not_found
    end
    get sealed_documents_path(token: sent)
    assert_response :success
    PersonalLink::Revocation.revoke!(@link, by: users(:one))
    get sealed_documents_path(token: sent)
    assert_response :not_found
    assert_match "もう一度", response.body
  end
end
