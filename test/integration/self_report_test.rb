require "test_helper"

# 本人の届けの画面(本人が開くページはログインなし)
class SelfReportPagesTest < ActionDispatch::IntegrationTest
  setup do
    ensure_organization
    @person = Person.create!(name: "会員　花子", address: "テスト市見本町1", email: "hanako@example.com")
    @person.memberships.create!(fiscal_year: FiscalYear.current.year, kind: "regular")
    @link = PersonalLink.issue!(@person)
  end

  test "ログインせずに届けられ、いまの登録内容は出ない" do
    get new_self_report_form_path(token: @link.token)
    assert_response :success
    assert_equal "no-referrer", response.headers["Referrer-Policy"]
    assert_match "会員　花子 さんの届け", response.body
    assert_select "label.nb-todoke-field input.nb-input[name=?]", "report[address]"
    assert_no_match "テスト市見本町1", response.body
    assert_no_match "hanako@example.com", response.body

    post self_report_form_path, params: {token: @link.token, unchanged: "1"}
    assert_redirected_to self_report_form_path
    follow_redirect!
    assert_match "届けを受け付けました", response.body

    post self_report_form_path, params: {token: @link.token, report: {address: "テスト市見本町2"}}
    assert_equal 2, SelfReport.count
  end

  test "入れ間違いは、打った内容を残して直してもらう" do
    post self_report_form_path, params: {token: @link.token, report: {address: "テスト市見本町2", moved_year: "2026", moved_month: "13"}}
    assert_response :unprocessable_entity
    assert_select "input[name='report[address]'][value=?]", "テスト市見本町2"
    assert_select "details[open]"
  end

  test "欄の形でない値は、何も入れていないものとする" do
    post self_report_form_path, params: {token: @link.token, report: "x"}
    assert_response :unprocessable_entity
    assert_equal 0, SelfReport.count
  end

  test "違う URL と止めた URL は使えない" do
    get new_self_report_form_path(token: "x")
    assert_response :not_found
    PersonalLink::Revocation.revoke!(@link, by: users(:one))
    post self_report_form_path, params: {token: @link.token, unchanged: "1"}
    assert_response :not_found
    assert_equal 0, SelfReport.count
  end

  test "役員には、移った日が必須だと出す" do
    @person.officer_terms.create!(role: "chair", starts_on: Date.current - 30, ends_on: Date.current + 300)
    get new_self_report_form_path(token: @link.token)
    assert_match "年と月は必ず入れてください", response.body
  end

  test "一覧・やること・人の画面に出て、認める・認めない" do
    first = SelfReport.submit!(@link, params: {address: "テスト市見本町2"})
    second = SelfReport.submit!(@link, unchanged: true)
    sign_in
    get todos_path(source: "self_report")
    assert_match "届けが届いた: 会員　花子", response.body
    get people_path
    assert_match "届け(届いた 2 件)", response.body
    get person_path(@person)
    assert_match "本人から届けがあります", response.body
    assert_match @link.token, response.body
    get self_reports_path
    assert_confirm_twice self_report_approval_path(first), "もう一度押すと認めます(元に戻せません)"

    post self_report_approval_path(first)
    assert_redirected_to self_reports_path
    post self_report_rejection_path(second), params: {reason: "重なったため"}
    post self_report_approval_path(second)
    assert_match "届いた届けではありません", flash[:alert]
    post self_report_rejection_path(second), params: {reason: "x"}
    assert_match "届いた届けではありません", flash[:alert]
    get self_reports_path
    assert_match "重なったため", response.body
    assert_equal "テスト市見本町2", Person.find(@person.id).address
    get person_path(@person)
    assert_match "登録内容を確かめた日", response.body
  end

  test "URL を作る・止める" do
    other = Person.create!(name: "会員　太郎")
    sign_in
    get person_path(other)
    assert_match "本人専用の URL を作る", response.body
    post person_personal_link_path(other)
    link = PersonalLink.active.find_by!(person: other)
    post personal_link_revocation_path(link)
    assert_redirected_to person_path(other, anchor: "self-report")
    post personal_link_revocation_path(link)
    assert_match "もう止めてあります", flash[:alert]
  end

  test "選んだ人にメールを送る。送れない人がいても、ほかは送る" do
    nobody = Person.create!(name: "会員　太郎")
    nobody.memberships.create!(fiscal_year: FiscalYear.current.year, kind: "regular")
    sign_in
    get new_personal_link_delivery_path
    assert_match "hanako@example.com", response.body
    assert_match "メールアドレスが無いので送れません", response.body

    post personal_link_deliveries_path, params: {subject: "確認", body: "{URL}"}
    assert_match "送る人を選んでください", flash[:alert]

    post personal_link_deliveries_path, params: {person_ids: [@person.id, nobody.id], subject: "確認", body: "{氏名} {URL}"}
    assert_match "1 人に送りました", flash[:notice]
    assert_match "メールアドレスがありません", flash[:alert]
    assert_includes ActionMailer::Base.deliveries.last.body.decoded, "/todoke/new?token=#{@link.token}"
    get new_personal_link_delivery_path
    assert_response :success
  end

  test "メールの送信でエラーになったら、記録せずに知らせる" do
    sign_in
    original = PersonalLinkMailer.method(:invitation)
    PersonalLinkMailer.define_singleton_method(:invitation) { |**| raise IOError }
    begin
      post personal_link_deliveries_path, params: {person_ids: [@person.id], subject: "確認", body: "{URL}"}
    ensure
      PersonalLinkMailer.define_singleton_method(:invitation, original)
    end
    assert_match "送れませんでした", flash[:alert]
    assert_equal 0, PersonalLink::Delivery.count
  end

  test "監査の役割には URL と送るボタンを出さず、認められない" do
    report = SelfReport.submit!(@link, unchanged: true)
    user = users(:one)
    user.update!(roles: %w[clerk auditor], role: "auditor")
    sign_in
    get person_path(@person)
    assert_no_match @link.token, response.body
    get new_personal_link_delivery_path
    assert_select "textarea[name=body]", false
    post self_report_approval_path(report)
    assert report.reload.received?
  end
end
