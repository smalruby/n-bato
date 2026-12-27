require "test_helper"

class Ledger::BookTest < ActiveSupport::TestCase
  setup do
    Kaikeiou::SiwakeImporter.new(file_fixture("siwake_sample.txt").binread, filename: "s.txt").import
    OpeningBalance.create!(fiscal_year: 2024, account: Account.find_by!(code: 100), amount: 10_000)
  end

  test "活動計算書と貸借対照表がつながる" do
    s = Ledger::Book.new.statement(2024)
    assert_equal 10_000, s.opening_net_assets
    assert_equal 5000 + 2000 + 3, s.revenue_total
    assert_equal 1200, s.program_expense_total
    assert_equal 84, s.admin_expense_total
    assert_equal 5719, s.net_assets_change
    assert_equal 15_719, s.closing_net_assets
    assert s.balanced?
    cash = Account.find_by!(code: 100)
    bank = Account.find_by!(code: 106)
    assert_equal 10_000 + 5000 - 1200 - 3000 + 2000 - 84, s.closing_balances[cash]
    assert_equal 3003, s.closing_balances[bank]
    assert_equal({Department.find_by!(code: 113) => 1200}, s.program_expense_by_department)
  end

  test "経常外の収益は足し、費用は引き、貸借対照表とつながる" do
    income, expense = [950, 960].map { |code| Account.create!(fiscal_year: 2024, code:, name: "見本科目#{code}") }
    cash = Account.find_by!(code: 100)
    [[cash, income, 50], [expense, cash, 20]].each_with_index do |(debit, credit, amount), i|
      JournalEntry.create!(entry_date: Date.new(2024, 9, 1), debit_account: debit, credit_account: credit, debit_amount: amount, credit_amount: amount, summary: "見本", slip_number: 100 + i)
    end
    s = Ledger::Book.new.statement(2024)
    assert_equal 30, s.extraordinary_change
    assert_equal 5719 + 30, s.net_assets_change
    assert s.balanced?
    lines = Ledger::Report.new(s).activity
    assert_equal [50, 20], %w[経常外収益計 経常外費用計].map { |label| lines.find { it.label == label }.amount }
  end

  test "法人税等は税引前の増減額から引き、貸借対照表とつながる。無ければ行を出さない" do
    before = Ledger::Book.new.statement(2024)
    assert_not_includes Ledger::Report.new(before).activity.map(&:label), "法人税、住民税及び事業税"
    assert_not_includes Ledger::Settlement.new(before).activity.map(&:label), "法人税、住民税及び事業税"
    tax = Account.create!(fiscal_year: 2024, code: 980, name: "見本の税")
    JournalEntry.create!(entry_date: Date.new(2025, 3, 31), debit_account: tax, credit_account: Account.find_by!(code: 100), debit_amount: 700, credit_amount: 700, summary: "見本", slip_number: 100)
    assert_equal "法人税等", tax.activity_group
    s = Ledger::Book.new.statement(2024)
    assert_equal [5719, 700, 5019], [s.change_before_tax, s.tax_total, s.net_assets_change]
    assert s.balanced?
    labels = %w[税引前当期正味財産増減額 法人税、住民税及び事業税 当期正味財産増減額]
    assert_equal [5719, 700, 5019], labels.map { |label| Ledger::Report.new(s).activity.find { it.label == label }.amount }
    assert_equal [5719, 700, 5019], labels.map { |label| Ledger::Settlement.new(s).activity.find { it.label == label }.amounts[3] }
  end

  test "仕訳の無い年度は前年度末を繰り越す" do
    travel_to Date.new(2027, 1, 1) do
      book = Ledger::Book.new
      assert_equal [2024, 2025], book.years
      s = book.statement(2025)
      assert_equal 15_719, s.opening_net_assets
      assert_equal 0, s.net_assets_change
      assert_equal 15_719, s.closing_net_assets
    end
  end
end
