require "test_helper"

# 年度を締める・締めを解く・次の年度を始める・再提出(デザインシステム「年度」)
class ClosingTest < ActionDispatch::IntegrationTest
  setup do
    sign_in
    [2024, 2025].each do |y|
      Account.create!(fiscal_year: y, code: 100, name: "現金")
      Account.create!(fiscal_year: y, code: 510, name: "受取寄付金")
    end
    FiscalPeriod.ensure!
    mark_closed(...2024)
    JournalEntry.create!(entry_date: Date.new(2024, 6, 1), debit_account: Account.for_year(2024, 100), credit_account: Account.for_year(2024, 510), amount: 3000)
    @report = AnnualReport.draft_for(2024).tap(&:save!)
    post procedures_path, params: {kind: "annual_report", period: 2024}
    @run = ProcedureRun.find_by!(kind: "annual_report", period: 2024)
  end

  test "提出を記録するまでは締められず、締めると次の年度の期首の残高ができる" do
    get procedure_path(@run, step: "close_year")
    assert_select ".nb-disabled-action button[aria-disabled=true]", text: "この年度を締める"
    assert_select ".nb-tip", text: /まだ締められません.*提出した日がまだ記録されていません/

    AnnualReport::Milestone.record!(@report, "submitted", on: Date.new(2026, 11, 24))
    post procedure_step_status_changes_path(@run, "close_year"), params: {status: "done", completed_on: "2026-11-25"}
    assert FiscalPeriod.for(2024).reload.closed?
    assert_equal 3000, OpeningBalance.find_by!(fiscal_year: 2025, account: Account.for_year(2025, 100)).amount
    assert_not FiscalPeriod.for(2025).provisional?
  end

  test "締めた年度を直したら、再提出の手順が出る" do
    AnnualReport::Milestone.record!(@report, "submitted", on: Date.new(2026, 11, 24))
    FiscalPeriod::Closing.close!(FiscalPeriod.for(2024))
    assert_equal "skipped", @run.step("resubmit").status

    entry = JournalEntry.first
    patch journal_entry_path(entry, format: :json), params: {journal_entry: {amount: "3,500"}, sheet_year: 2024, reason: "金額の誤り", undo_scope: "journal_entries"}
    assert response.parsed_body["ok"]
    assert @report.reload.resubmit_needed_on
    assert_not_equal "skipped", ProcedureRun.find(@run.id).step("resubmit").status
  end

  test "締めを解くには理由が要り、新しい年度が締めてあると解けない" do
    FiscalPeriod::Closing.close!(FiscalPeriod.for(2024))
    post fiscal_period_reopening_path(2024), params: {reason: ""}
    assert FiscalPeriod.for(2024).reload.closed?
    post fiscal_period_reopening_path(2024), params: {reason: "監査で誤りが見つかった"}
    assert_not FiscalPeriod.for(2024).reload.closed?
  end

  # 提出 → 手順から締める → 会計の画面で締めを解く
  def submit_close_and_reopen
    AnnualReport::Milestone.record!(@report, "submitted", on: Date.new(2026, 6, 24))
    post procedure_step_status_changes_path(@run, "close_year"), params: {status: "done", completed_on: "2026-06-25"}
    post fiscal_period_reopening_path(2024), params: {reason: "架空の誤り"}
  end

  def close_step = ProcedureRun.find(@run.id).step("close_year")

  test "締めを解くと、手順は「締め直しが要る」に戻り、手続きの画面から締め直せる" do
    submit_close_and_reopen
    step = close_step
    assert_equal ["current", "締め直しが要る", nil], [step.status, step.status_label, step.done_on]
    assert_equal "done", step[:status], "前に済みにした記録は残る"
    get procedure_path(@run, step: "close_year")
    assert_select ".nb-flash--alert", text: /締めを解きました\(理由: 架空の誤り\)/
    assert_select ".nb-step-meta", text: "締め直しが要る"
    assert_select "button", text: "この年度を締める"

    post procedure_step_status_changes_path(@run, "close_year"), params: {status: "done", completed_on: "2026-07-01"}
    step = close_step
    assert_equal ["done", Date.new(2026, 7, 1), Date.new(2026, 7, 1)], [step.status, step.done_on, step.completed_on]
    assert_equal 2, FiscalPeriod.for(2024).closings.size
    assert_equal 2, step.status_changes.size
    assert_equal ["final", "この年度を締める"], AuditOperation.order(:id).last.then { [it.kind, it.label] }
    assert_nil @report.reload.resubmit_needed_on, "何も直していなければ、出し直しの印は付けない"

    # 二度押し
    assert_no_difference("FiscalPeriod::Closing.count") { post procedure_step_status_changes_path(@run, "close_year"), params: {status: "done"} }
    assert_empty ModelVerification.mismatches
  end

  test "会計の画面から締め直しても手順は済みになり、済んだ日は締めた日になる。直していれば期首の残高と出し直しの印が付く" do
    submit_close_and_reopen
    get fiscal_year_path(2024)
    assert_select ".nb-flash--alert", text: /締め直しが要ります/
    assert_confirm_twice fiscal_period_closing_path(2024), "もう一度押すと締め直します"

    JournalEntry.find_by!(fiscal_year: 2024).update!(amount: 5000)
    post fiscal_period_closing_path(2024)
    assert_equal "2024年度(令和6年度)を締め直しました", flash[:notice].sub("（", "(").sub("）", ")")
    assert_equal 5000, OpeningBalance.find_by!(fiscal_year: 2025, account: Account.for_year(2025, 100)).amount
    assert_equal ["done", Date.current], [close_step.status, close_step.done_on]
    assert_equal Date.current, @report.reload.resubmit_needed_on
    assert_equal "2024年度を締め直した", AuditOperation.where(kind: "final").order(:id).last.label.sub(/\(.*\)/, "")

    post fiscal_period_closing_path(2024)
    assert_match "もう締めてあります", flash[:alert]
  end

  test "会計の画面から締められるのは締め直しだけ。前の年度が締めていなければ理由を出す" do
    post fiscal_period_closing_path(2024)
    assert_match "手続き「事業報告書等の提出」から", flash[:alert]

    submit_close_and_reopen
    FiscalPeriod.create!(year: 2023)
    get fiscal_year_path(2024)
    assert_select ".nb-disabled-action button[aria-disabled=true]", text: "この年度を締め直す"
    post fiscal_period_closing_path(2024)
    assert_match "2023年度", flash[:alert]
    assert_not FiscalPeriod.for(2024).closed?
  end

  test "提出の記録が無いまま締めてあった年度(導入時の記録)も、解いたあとに締め直せる" do
    mark_closed(2024)
    post fiscal_period_reopening_path(2024), params: {reason: "架空の誤り"}
    assert_nil @report.reload.submitted_on
    assert_nil close_step.complete_blocked_reason
    post fiscal_period_closing_path(2024)
    assert FiscalPeriod.for(2024).closed?
    assert_equal "done", close_step.status
  end

  test "締めを解いている間の変更も、「締めたあとの変更」に出る" do
    submit_close_and_reopen
    JournalEntry.find_by!(fiscal_year: 2024).update!(amount: 5000)
    get changes_path(year: 2024, after_close: 1)
    assert_select "td", text: /5,?000/
  end

  test "次の年度を始めると、前の年度の科目・会員の記録を写す" do
    Current.working_year = 2025
    person = Person.create!(name: "会員A", address: "テスト市")
    Current.working_year = nil
    last = FiscalPeriod.maximum(:year)
    post fiscal_periods_path
    assert FiscalPeriod.for(last + 1)
    assert Account.for_year(last + 1, 100)
    assert_equal "テスト市", person.reload.record_for(last + 1)&.address if person.record_for(last)
  end

  test "変更の記録は年度ごとに並び、締めたあとの変更だけに絞れ、理由も出る" do
    FiscalPeriod::Closing.close!(FiscalPeriod.for(2024), on: Date.current - 1)
    entry = JournalEntry.first
    patch journal_entry_path(entry, format: :json), params: {journal_entry: {amount: "3,500"}, sheet_year: 2024, reason: "金額の誤り", undo_scope: "journal_entries"}
    get changes_path(year: 2024)
    assert_select "td", text: "金額の誤り"
    get changes_path(after_close: 1)
    assert_select "tbody tr", 1
    get changes_path(after_close: 1, print: 1)
    assert_select "h1", text: "変更の記録"
  end
end
