require "test_helper"

# 合計残高試算表の画面と PDF、会計王の試算表との突き合わせ(#147)
class TrialBalancesTest < ActionDispatch::IntegrationTest
  setup do
    import_sample
    ensure_organization
    FiscalPeriod.ensure!
    sign_in
  end

  test "年度の画面から開き、月を切り替え、PDF を出す" do
    get fiscal_year_path(2025)
    assert_select "a[href=?]", fiscal_year_trial_balance_path(2025), text: "合計残高試算表"
    get fiscal_year_trial_balance_path(2025)
    assert_select "h1", /年度のまとめ/
    assert_select "a[aria-current=page]", "年度のまとめ"
    assert_select "table.nb-sheet a[href=?]", fiscal_year_ledger_path(2025, 100)

    get fiscal_year_trial_balance_path(2025, month: 4)
    assert_select "h1", /4月/
    get fiscal_year_trial_balance_path(2025, month: 13)
    assert_redirected_to fiscal_years_path
    get fiscal_year_trial_balance_path(2016)
    assert_match "この期間の動きと残高はありません", response.body
    assert_pdf fiscal_year_trial_balance_path(2025, month: 4, format: :pdf)
    assert_match "合計残高試算表", PdfRenderer::Fake.last_html
  end

  test "会計王の試算表を貼ると残高を比べる。何も保存せず、監査の役割でも使える" do
    trial = Ledger::TrialBalance.new(Ledger::Book.new.statement(2025))
    same = trial.rows.map { "#{it.account.code}\t#{it.account.name}\t#{it.closing}" }.join("\n")
    users(:one).update!(role: "auditor") if User.column_names.include?("role")
    assert_no_difference -> { AuditOperation.count } do
      post fiscal_year_trial_balance_comparison_path(2025), params: {pasted: same}
      assert_response :success
      assert_match "残高はすべて同じです", response.body
      post fiscal_year_trial_balance_comparison_path(2025), params: {pasted: "100\t現金\t1"}
      assert_select "td.is-error"
      assert_match "科目の残高が違います", response.body
      post fiscal_year_trial_balance_comparison_path(2025), params: {pasted: "読めない文"}
      assert_match "科目を 1 つも読めませんでした", response.body
    end
  end
end
