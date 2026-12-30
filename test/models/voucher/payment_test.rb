require "test_helper"

# 支払い方と部門の決まり、自分で入れる仕訳(#140、docs/adr/0042)
class Voucher::PaymentTest < ActiveSupport::TestCase
  setup do
    Kaikeiou::SiwakeImporter.new(file_fixture("siwake_sample.txt").binread, filename: "s.txt").import
    Account.create!(fiscal_year: 2025, code: 305, name: "未  払  金")
    @payer = Person.create!(name: "見本太郎")
    @user = users(:one)
  end

  def voucher(**attrs) = Voucher.create!(kind: "receipt", description: "ケーブル", **attrs)
  def account(code) = Account.find_by!(fiscal_year: 2025, code:)

  def proposal(voucher, credit: 100, date: Date.new(2025, 6, 1))
    JournalProposal.propose!(voucher:, model: "test", entry_date: date, debit_account: account(658), debit_department: Department.find_by!(fiscal_year: 2025, code: 113),
      credit_account: account(credit), amount: 1980, summary: "消耗品を買った", rationale: "テスト", confidence: "high")
  end

  test "立替は、だれが立て替えたかが要る。立替でなければ人は持たない" do
    v = Voucher.new(kind: "receipt", description: "x", payment_method: "reimbursement")
    assert_not v.valid?
    assert_match "だれが立て替えたか", v.errors.full_messages.join
    assert_nil voucher(payment_method: "cash", payer: @payer).payer
    assert_equal "立替: 見本太郎さん", voucher(payment_method: "reimbursement", payer: @payer).payment_label
    assert_equal "法人の現金", voucher(payment_method: "cash").payment_label
    assert_nil voucher.payment_label
  end

  test "AI が現金と答えても、立替なら貸方は未払金で記帳する。提案の行は書き換えない" do
    v = voucher(payment_method: "reimbursement", payer: @payer)
    p = proposal(v)
    entry = JournalProposal::Approval.approve!(p, by: @user).journal_entry
    assert_equal "未払金", entry.credit_account.display_name
    assert_equal "現金", p.reload.credit_account.display_name
  end

  test "あとから支払い方と部門を決めても、確認待ちの提案に効く。人が直した科目は決まりより優先する" do
    v = voucher
    p = proposal(v)
    assert_equal "現金", p.draft_entry.credit_account.display_name
    code = Department.where(fiscal_year: 2025).where.not(code: 113).first.code
    v.update!(payment_method: "unpaid", department_code: code)
    p.reload
    assert_equal ["未払金", code], [p.draft_entry.credit_account.display_name, p.draft_entry.debit_department.code]
    entry = JournalProposal::Approval.approve!(p, by: @user, entry: {credit_account_id: account(100).id}).journal_entry
    assert_equal "現金", entry.credit_account.display_name
  end

  test "その年度に科目が無ければ、違う科目で記帳せずに選んでもらう" do
    Account.where(fiscal_year: 2025, code: 305).delete_all
    p = proposal(voucher(payment_method: "reimbursement", payer: @payer))
    assert_nil p.draft_entry.credit_account
    assert_raises(ActiveRecord::RecordInvalid) { JournalProposal::Approval.approve!(p, by: @user) }
  end

  test "記帳したあとは支払い方を変えられない(決めていなかったものを決めるのはよい)" do
    v = voucher
    JournalProposal::Approval.approve!(proposal(v), by: @user)
    assert v.reload.update(payment_method: "cash")
    assert_not v.update(payment_method: "bank")
    assert_match "仕訳を取り消してから", v.errors.full_messages.join
  end

  test "自分で仕訳を入れると、前の提案は取り下げになり、AI のエラーの証憑も記帳済みになる" do
    v = voucher
    old = proposal(v)
    v.update!(status: "error", ai_error: "x")
    entry = v.book_manually!(by: @user, entry_date: Date.new(2025, 6, 1), amount: 300, debit_account_id: account(658).id, credit_account_id: account(100).id).journal_entry
    assert_equal "booked", v.reload.status
    assert_equal "withdrawn", old.reload.status
    assert_match "人が入力", entry.memo
    assert_empty ModelVerification.voucher_mismatches
    assert_raises(ArgumentError) { v.book_manually!(by: @user) }

    JournalEntry::Cancellation.cancel!(entry, by: @user, reason: "まちがい")
    assert_equal "proposed", v.reload.status
  end

  test "同じ日付・金額の証憑を知らせる(記帳しないものは除く)" do
    a = voucher(issued_on: Date.new(2025, 6, 1), amount: 500)
    b = voucher(issued_on: Date.new(2025, 6, 1), amount: 500)
    voucher(issued_on: Date.new(2025, 6, 1), amount: 500, status: "rejected")
    assert_equal [a], b.possible_duplicates.to_a
    assert_empty voucher.possible_duplicates
  end
end
