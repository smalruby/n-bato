require "test_helper"

class VoucherFlowTest < ActionDispatch::IntegrationTest
  setup do
    import_sample
    sign_in
  end

  test "証憑を登録して、提案を直してから承認する" do
    post vouchers_path, params: {voucher: {kind: "receipt", issued_on: "2025-06-01", description: "ケーブルを買った",
                                           files: [fixture_file_upload("receipt.png", "image/png")]}}
    voucher = Voucher.last
    assert_redirected_to voucher_path(voucher)
    assert voucher.files.attached?
    get voucher_path(voucher)
    assert_confirm_twice voucher_path(voucher), "もう一度押すと、この証憑を削除します"

    proposal = JournalProposal.propose!(
      voucher:, model: "test", entry_date: Date.new(2025, 6, 1), debit_account: Account.find_by!(code: 658), debit_department: Department.find_by!(code: 113),
      credit_account: Account.find_by!(code: 100), amount: 1980, summary: "消耗品を買った", rationale: "テスト", confidence: "high"
    )
    voucher.advance_status!
    get voucher_path(voucher)
    assert_select "button", "この内容で記帳する"

    assert_difference -> { JournalEntry.count }, 1 do
      post journal_proposal_approval_path(proposal), params: {journal_proposal: {amount: 2080, sub_summary: "HDMI"}}
    end
    entry = JournalEntry.order(:id).last
    assert_equal 2080, entry.amount
    assert_equal "HDMI", entry.sub_summary
    assert_equal users(:one), entry.approved_by
    assert_equal "booked", voucher.reload.status

    assert_no_difference -> { JournalEntry.count } do
      post journal_proposal_approval_path(proposal)
    end
  end

  test "締めた年度の日付の提案は、理由を書かないと記帳できない" do
    FiscalPeriod.ensure!
    mark_closed(..2025)
    voucher = Voucher.create!(kind: "memo", description: "架空の買い物", issued_on: "2025-06-01")
    ids = {debit_account_id: Account.for_year(2025, 658).id, credit_account_id: Account.for_year(2025, 100).id}
    proposal = JournalProposal.propose!(voucher:, model: "test", entry_date: Date.new(2025, 6, 1), amount: 1980, summary: "架空の買い物", rationale: "テスト", confidence: "high", **ids)
    voucher.advance_status!
    get voucher_path(voucher)
    assert_select "input[name=reason][required]", 1

    assert_no_difference -> { JournalEntry.count } do
      post journal_proposal_approval_path(proposal)
      assert_match "締めた年度です。記帳する理由を書いてください", flash[:alert]
      # 自分で記帳するときも同じ。打った内容は消えない
      post voucher_manual_entry_path(voucher), params: {journal_entry: {entry_date: "2025-06-01", amount: 1980, summary: "架空の摘要", **ids}}
      assert_response :unprocessable_content
      assert_select ".nb-flash--alert", text: /記帳する理由を書いてください/
      assert_select "input[value='架空の摘要']"
    end
    assert proposal.reload.proposed?

    post journal_proposal_approval_path(proposal), params: {reason: "領収書が後から見つかった"}
    assert_equal "booked", voucher.reload.status
    assert_equal ["final", "領収書が後から見つかった"], AuditOperation.order(:id).last.then { [it.kind, it.reason] }

    get new_voucher_manual_entry_path(voucher)
    assert_redirected_to voucher_path(voucher)
    post voucher_manual_entry_path(voucher), params: {journal_entry: {amount: 1}}
    assert_match "もう記帳してあります", flash[:alert]
  end

  test "ファイルも説明も無い証憑は登録できない" do
    post vouchers_path, params: {voucher: {kind: "receipt", description: ""}}
    assert_response :unprocessable_entity
  end

  test "API キーが無いと AI の提案は使えない旨を表示する" do
    get vouchers_path
    assert_match "ANTHROPIC_API_KEY", response.body
  end
end
