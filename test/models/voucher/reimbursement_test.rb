require "test_helper"

# 立替の返金(#140、docs/adr/0042)
class Voucher::ReimbursementTest < ActiveSupport::TestCase
  setup do
    travel_to Date.new(2025, 9, 20)
    Kaikeiou::SiwakeImporter.new(file_fixture("siwake_sample.txt").binread, filename: "s.txt").import
    FiscalPeriod.ensure!
    Account.create!(fiscal_year: 2025, code: 305, name: "未  払  金")
    Account.create!(fiscal_year: 2025, code: 106, name: "普通  預金") unless Account.named("普通預金", 2025)
    @user = users(:one)
    @payer = Person.create!(name: "見本太郎")
  end

  def booked(amount: 500, on: Date.new(2025, 9, 9), payer: @payer, **entry)
    voucher = Voucher.create!(kind: "receipt", description: "コピー用紙", payment_method: "reimbursement", payer:)
    voucher.book_manually!(by: @user, entry_date: on, amount:, debit_account_id: account(658).id, credit_account_id: account(305).id, summary: "消耗品を買った", **entry).journal_entry
  end

  def account(code) = Account.find_by!(fiscal_year: 2025, code:)

  def reimburse(entries, person: @payer, payment_method: "cash", reimbursed_on: Date.current)
    Voucher::Reimbursement.reimburse!(person, entries:, payment_method:, reimbursed_on:, by: @user)
  end

  def payable_balance = Ledger::Book.new.balance_as_of(account(305), Date.current)

  test "まとめて返すと、未払金 / 現金 の仕訳が 1 件でき、未払金が 0 になり、一覧から消える" do
    entries = [booked, booked(amount: 1200, on: Date.new(2025, 9, 12))]
    assert_equal 1700, payable_balance
    assert_equal entries.map(&:id), Voucher::Reimbursement.outstanding_entries.map(&:id)

    r = reimburse(entries)
    e = r.journal_entry
    assert_equal [1700, "未払金", "現金", Date.new(2025, 9, 20)], [e.amount, e.debit_account.display_name, e.credit_account.display_name, e.entry_date]
    assert_equal @user, e.approved_by
    assert_equal 2, r.entries.count
    assert_equal 0, payable_balance
    assert_empty Voucher::Reimbursement.outstanding_entries
    assert_equal r, entries.first.reload.active_reimbursement
  end

  test "振込で返すと、貸方は普通預金" do
    assert_equal "普通預金", reimburse([booked], payment_method: "bank").journal_entry.credit_account.display_name
  end

  test "二重に返せない。ほかの人の立替も混ぜられない" do
    entry = booked
    reimburse([entry])
    assert_raises(ArgumentError) { reimburse([entry]) }.then { assert_match "返金済みか", it.message }
    other = booked(payer: Person.create!(name: "見本花子"))
    assert_raises(ArgumentError) { reimburse([other]) }
    assert_equal 1, Voucher::Reimbursement.count
  end

  test "返した日・返し方・選んだ件を確かめる" do
    entry = booked
    {{entries: []} => "選んでください", {reimbursed_on: nil} => "返した日を入れて", {payment_method: "x"} => "返し方",
     {reimbursed_on: Date.new(2025, 9, 21)} => "先の日付", {reimbursed_on: Date.new(2025, 9, 8)} => "より前です"}.each do |bad, message|
      args = {entries: [entry], payment_method: "cash", reimbursed_on: Date.current}.merge(bad)
      assert_raises(ArgumentError) { Voucher::Reimbursement.reimburse!(@payer, by: @user, **args) }.then { assert_match message, it.message }
    end
    assert_equal 0, Voucher::Reimbursement.count
  end

  test "始めていない年度・締めた年度には記帳しない。科目が無いときも理由を出す" do
    entry = booked
    FiscalPeriod.for(2025).update_columns(closed_on: Date.current)
    assert_raises(ArgumentError) { reimburse([entry]) }.then { assert_match "締めた年度", it.message }
    travel_to Date.new(2031, 5, 1)
    assert_raises(ArgumentError) { reimburse([entry]) }.then { assert_match "まだ始めていません", it.message }
    assert_raises(ArgumentError) { Account.named!("未払金", 2031) }.then { assert_match "「未払金」がありません", it.message }
  end

  test "返金の仕訳は直せず、取り消すと立替が未返金に戻る。返金済みの立替は先に取り消せない" do
    entry = booked
    r = reimburse([entry])
    assert_not r.journal_entry.editable?
    assert_match "返した記録として残す", r.journal_entry.edit_blocked_reason.reason
    entry.reload
    assert_not entry.cancellable?
    assert_match "返金済み", entry.edit_blocked_reason.reason
    assert_raises(ArgumentError) { JournalEntry::Cancellation.cancel!(entry, by: @user, reason: "まちがい") }.then { assert_match "先に返金の仕訳", it.message }

    JournalEntry::Cancellation.cancel!(r.journal_entry, by: @user, reason: "返した日のまちがい")
    assert_equal [entry.id], Voucher::Reimbursement.outstanding_entries.map(&:id)
    assert JournalEntry.find(entry.id).cancellable?
    assert_equal 500, reimburse([entry]).amount
  end

  test "貸方を未払金でないものに直した立替は、未返金に数えない" do
    booked(credit_account_id: account(100).id)
    assert_empty Voucher::Reimbursement.outstanding_entries
  end

  test "引き出しを記帳すると 現金 / 普通預金 の仕訳になる" do
    e = JournalEntry.record_cash_withdrawal!(amount: 3000, on: Date.current, by: @user)
    assert_equal ["現金", "普通預金", 3000], [e.debit_account.display_name, e.credit_account.display_name, e.amount]
    assert e.editable?
    [[nil, 100, "引き出した日"], [Date.current, 0, "引き出した金額"], [Date.current + 1, 100, "先の日付"]].each do |on, amount, message|
      assert_raises(ArgumentError) { JournalEntry.record_cash_withdrawal!(amount:, on:, by: @user) }.then { assert_match message, it.message }
    end
  end

  test "立て替えた人・返した人は、名簿から消せない" do
    booked
    assert_not @payer.destroy
  end
end
