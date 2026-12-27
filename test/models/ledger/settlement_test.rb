require "test_helper"

# 決算報告書(会計王の書式に準じた冊子。#128)
class Ledger::SettlementTest < ActiveSupport::TestCase
  setup do
    Kaikeiou::SiwakeImporter.new(file_fixture("siwake_sample.txt").binread, filename: "s.txt").import
    OpeningBalance.create!(fiscal_year: 2024, account: account(100), amount: 10_000)
    @cash = account(100)
    @dept = Department.find_by!(fiscal_year: 2024, code: 113)
  end

  def account(code, **attributes)
    Account.find_by(fiscal_year: 2024, code:) || Account.create!(fiscal_year: 2024, code:, name: "見本科目#{code}", **attributes)
  end

  def entry(debit, credit, amount, debit_department: nil)
    JournalEntry.create!(entry_date: Date.new(2024, 9, 1), debit_account: debit, credit_account: credit, debit_amount: amount, credit_amount: amount,
      debit_department:, summary: "見本", slip_number: JournalEntry.maximum(:slip_number).to_i + 1)
  end

  def settlement = Ledger::Settlement.new(Ledger::Book.new.statement(2024))
  def find(rows, label) = rows.find { it.label == label } || flunk("#{label} の行がありません: #{rows.map(&:label)}")

  test "貸借対照表は小区分・流動・資産の順に右の列へ合計し、最後に二重線を引く" do
    [100, 106].each { account(it).update!(group_name: "現金・預金") }
    rows = settlement.balance_sheet
    assert_equal ["《資産の部》", "【流動資産】", "（現金・預金）", "現金", "普通預金", "現金・預金 計", "流動資産合計", "資産合計",
      "《負債の部》", "【流動負債】", "流動負債合計", "負債合計", "《正味財産の部》", "前期繰越正味財産", "当期正味財産増減額", "正味財産合計", "負債及び正味財産合計"], rows.map(&:label)
    assert_equal({1 => 15_719}, find(rows, "現金・預金 計").amounts)
    assert_equal({2 => 15_719}, find(rows, "流動資産合計").amounts)
    assert_equal({3 => 15_719}, find(rows, "資産合計").amounts)
    assert_equal({3 => :double}, find(rows, "資産合計").rules)
    assert_equal({1 => :single}, find(rows, "普通預金").rules)
    assert_empty find(rows, "現金").rules
    assert_equal({3 => 15_719}, find(rows, "負債及び正味財産合計").amounts)
  end

  test "固定資産と負債は、残高があるときに行が出て、合計がつながる" do
    entry(account(200), @cash, 4_000)
    entry(@cash, account(300), 700)
    rows = settlement.balance_sheet
    assert_equal({2 => 4_000}, find(rows, "固定資産合計").amounts)
    assert_equal({2 => :single}, find(rows, "固定資産合計").rules)
    assert_empty find(rows, "流動資産合計").rules
    assert_equal({3 => 16_419}, find(rows, "資産合計").amounts)
    assert_equal({3 => 700}, find(rows, "負債合計").amounts)
    assert_equal({3 => 16_419}, find(rows, "負債及び正味財産合計").amounts)
  end

  test "財産目録は正味財産の 1 行で終わる" do
    rows = settlement.inventory
    assert_equal "正味財産", rows.last.label
    assert_empty find(rows, "資産合計").rules
    assert_equal({3 => 15_719}, rows.last.amounts)
    assert_equal({3 => :double}, rows.last.rules)
  end

  test "活動計算書は、金額のある区分だけを出し、事業費と管理費を分けて合計する" do
    entry(@cash, account(501), 1_000)
    entry(@cash, account(950), 50)
    entry(account(960), @cash, 20)
    rows = settlement.activity
    assert_not_includes rows.map(&:label), "【受取助成金等】"
    # 科目が 2 つある区分は、内訳の列に並べて最後の行に小計を書く。1 つなら小計の列だけ
    assert_equal({1 => 5_000}, find(rows, "正会員受取会費").amounts)
    assert_equal({1 => 1_000, 2 => 6_000}, find(rows, "見本科目501").amounts)
    assert_equal({2 => 2_000}, find(rows, "受取寄付金").amounts)
    assert_equal({3 => 8_003}, find(rows, "経常収益　計").amounts)
    assert_equal({2 => 1_200}, find(rows, "事業費　計").amounts)
    assert_equal({2 => 84}, find(rows, "管理費　計").amounts)
    assert_equal({3 => 1_284}, find(rows, "経常費用　計").amounts)
    assert_equal({3 => 6_719}, find(rows, "当期経常増減額").amounts)
    assert_equal({3 => 50}, find(rows, "経常外収益　計").amounts)
    assert_equal({3 => 20}, find(rows, "経常外費用　計").amounts)
    assert_equal({3 => 6_749}, find(rows, "当期正味財産増減額").amounts)
    assert_equal({3 => 16_749}, rows.last.amounts)
  end

  test "事業費の内訳は科目 × 部門で、列が多ければ分け、合計が事業費の計と合う" do
    (111..119).each { |c| Department.find_or_create_by!(fiscal_year: 2024, code: c) { |d| d.name = "見本#{c}事業" } }
    entry(account(600), @cash, 300, debit_department: @dept)
    entry(account(658), @cash, 40) # 部門の無い仕訳
    sheets = settlement.breakdown
    assert_equal 3, sheets.size
    assert_equal [5, 5, 2], sheets.map { it.columns.size }
    assert_equal ["部門なし", "合計"], sheets.last.columns
    assert_equal [40, 1_540], sheets.last.rows.last[1]
    assert_equal ["人件費計", [300], :subtotal], sheets.first.rows.find { it.first == "人件費計" }.then { |l, a, t| [l, a.reject(&:zero?), t] }
  end

  test "部門が 1 つも無くても、合計の列を出す" do
    JournalEntry.delete_all
    Department.delete_all
    sheets = settlement.breakdown
    assert_equal [["合計"]], sheets.map(&:columns)
    assert_equal ["合計", [0], :total], sheets.first.rows.last
  end
end
