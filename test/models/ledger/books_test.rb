require "test_helper"

# 仕訳帳と、現金出納帳・預金出納帳(#149)
class Ledger::BooksTest < ActiveSupport::TestCase
  setup do
    @a = {100 => "現      金", 106 => "普通  預金", 130 => "未収金", 510 => "受取寄付金", 658 => "消耗品費(事業)"}
      .to_h { |code, name| [code, Account.create!(fiscal_year: 2025, code:, name:)] }
    OpeningBalance.create!(fiscal_year: 2025, account: @a[100], amount: 1000)
    entry("2025-04-30", 658, 100, 800)
    entry("2025-04-01", 100, 510, 5000)
    entry("2025-05-01", 106, 100, 2000)
    entry("2026-03-31", 658, 106, 500)
  end

  def entry(date, debit, credit, amount) = JournalEntry.create!(entry_date: date, debit_account: @a[debit], credit_account: @a[credit], amount:)
  def period(month = nil) = Ledger::Period.new(fiscal_year: FiscalYear.new(2025), month:)
  def journal(month = nil) = Ledger::JournalBook.new(Ledger::Book.new.statement(2025), period(month))
  def cash_book(code, month = nil) = Ledger::CashBook.new(Ledger::Book.new, @a[code], period(month))

  test "仕訳帳: 日付の順に並び、月ごとの計の合計が年度の合計になる" do
    assert_equal [5000, 800, 2000, 500], journal.entries.map(&:amount)
    assert_equal [[4, 5800], [5, 2000], [3, 500]], journal.months.map { [it.number, it.total] }
    assert_equal 8300, journal.total
    assert_equal [2000], journal(5).entries.map(&:amount)
    assert_equal [500], journal(3).entries.map(&:amount)
    assert_empty journal(6).months
  end

  test "仕訳帳: 取り消した仕訳は入れず、その期間の伝票の番号を出す" do
    wrong = entry("2025-05-10", 658, 100, 99)
    JournalEntry::Cancellation.cancel!(wrong, by: users(:one), reason: "二重に入れた")
    assert_not_includes journal.entries, wrong
    assert_equal [wrong.slip_number], journal.cancelled_slips
    assert_equal [wrong.slip_number], journal(5).cancelled_slips
    assert_empty journal(4).cancelled_slips
  end

  test "出納帳: 前の月の残高が次の月の繰越になり、年度の終わりの残高は元帳と同じ" do
    year = cash_book(100)
    assert_equal [1000, 5000, 2800, 3200], [year.opening, year.income, year.expense, year.closing]
    assert_equal [[4, 5000, 800, 5200], [5, 0, 2000, 3200]], year.months.map { [it.number, it.income, it.expense, it.closing] }
    assert_equal Ledger::Book.new.account_ledger(@a[100], 2025)[:closing], year.closing
    Ledger::Period::MONTHS.each_cons(2) { |a, b| assert_equal cash_book(100, a).closing, cash_book(100, b).opening }
    assert_equal [1000, 5200], [cash_book(100, 4).opening, cash_book(100, 4).closing]
    assert_equal [2000, 1500], [cash_book(106, 3).opening, cash_book(106, 3).closing]
  end

  test "出納帳を作るのは現金・預金の科目だけ。名前に現金が入れば現金出納帳、ほかは預金出納帳" do
    assert_equal [@a[100], @a[106]], Ledger::CashBook.accounts(Ledger::Book.new.statement(2025))
    assert_equal %w[現金出納帳 預金出納帳], [@a[100], @a[106]].map(&:cash_book_title)
    bank = Account.new(fiscal_year: 2025, code: 107, name: "見本銀行", group_name: "現金・預金", category: "asset")
    assert bank.cash_or_deposit?
    assert_equal "預金出納帳", bank.cash_book_title
    assert_not @a[130].cash_or_deposit?
    assert_not Account.new(code: 311, name: "預金利息の預り", category: "liability").cash_or_deposit?
  end
end
