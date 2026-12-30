require "test_helper"

# 合計残高試算表と、会計王の試算表との突き合わせ(#147)
class Ledger::TrialBalanceTest < ActiveSupport::TestCase
  setup do
    @a = {100 => "現      金", 106 => "普通預金", 305 => "未払金", 510 => "受取寄付金", 658 => "消耗品費(事業)", 758 => "消耗品費(管理)", 950 => "雑収入", 960 => "雑損失"}
      .to_h { |code, name| [code, Account.create!(fiscal_year: 2025, code:, name:)] }
    OpeningBalance.create!(fiscal_year: 2025, account: @a[100], amount: 1000)
    OpeningBalance.create!(fiscal_year: 2025, account: @a[305], amount: 300)
    entry("2025-04-01", 100, 510, 5000)
    entry("2025-04-30", 658, 100, 800)
    entry("2025-05-01", 305, 100, 300)
    entry("2026-01-10", 960, 100, 50)
    entry("2026-03-31", 100, 950, 20)
  end

  def entry(date, debit, credit, amount) = JournalEntry.create!(entry_date: date, debit_account: @a[debit], credit_account: @a[credit], amount:)
  def statement = Ledger::Book.new.statement(2025)
  def trial(month = nil) = Ledger::TrialBalance.new(statement, month:)
  def row(trial, code) = trial.rows.find { it.account.code == code }&.then { [it.opening, it.debit, it.credit, it.closing] }

  test "年度のまとめの残高は、貸借対照表・活動計算書の数字と同じで、借方と貸方の合計が合う" do
    t = trial
    closing = t.rows.select { it.account.balance_sheet? }.to_h { [it.account, it.closing] }.reject { |_, v| v.zero? }
    assert_equal statement.closing_balances, closing
    activity = t.rows.select { it.account.activity? }.to_h { [it.account, it.closing] }
    assert_equal statement.activity_amounts, activity
    assert_equal [1000, 5020, 1150, 4870], row(t, 100)
    assert_equal [6170, 6170], [t.debit_total, t.credit_total]
    assert_equal [statement.opening_net_assets, statement.closing_net_assets], [t.opening_net_assets, t.closing_net_assets]
    assert_equal ["資産", "負債", "経常収益", "事業費", "経常外収益", "経常外費用"], t.sections.map(&:label)
    asset = t.sections.first
    assert_equal [1000, 5020, 1150, 4870], [asset.opening, asset.debit, asset.credit, asset.closing]
  end

  test "月ごと: 前の月の残高が次の月の前残になり、月の終わりの日まで入る" do
    assert_equal [1000, 5000, 800, 5200], row(trial(4), 100)
    assert_equal [5200, 0, 300, 4900], row(trial(5), 100)
    assert_equal [300, 300, 0, 0], row(trial(5), 305)
    assert_nil row(trial(6), 305), "動きも残高も無い科目は出さない"
    Ledger::TrialBalance::MONTHS.each_cons(2) do |a, b|
      before = trial(a).rows.to_h { [it.account.code, it.closing] }.reject { |_, v| v.zero? }
      assert_equal before, trial(b).rows.to_h { [it.account.code, it.opening] }.reject { |_, v| v.zero? }, "#{a}月 → #{b}月"
    end
    assert_equal trial.rows.to_h { [it.account.code, it.closing] }, trial(3).rows.to_h { [it.account.code, it.closing] }.merge(305 => 0)
    assert_equal [Date.new(2026, 1, 1), Date.new(2026, 1, 31)], [trial(1).starts_on, trial(1).ends_on]
    assert_raises(ArgumentError) { trial(13) }
  end

  test "突き合わせ: コードか名前で読み、違う科目を先に出す。無い科目は 0 として比べる" do
    text = ["コード\t科目\t前残\t借方\t貸方\t残高", "100\t現　　金\t1,000\t5,020\t1,150\t4,870", "受取寄付金\t0\t0\t5,000\t¥5,000", "658,消耗品費（事業）,\"900\"",
      "950,雑収入,△20", "消耗品費\t10", "資産合計\t4,870", "100\t現金\t1", "960\t雑損失", "\"壊れた,行"].join("\r\n")
    c = Ledger::TrialBalanceComparison.new(trial, text)
    assert_equal 4, c.read_count
    assert_equal [[658, 800, 900, -100], [950, 20, -20, 40], [960, 50, 0, 50]], c.differences.map { [it.account.code, it.ours, it.theirs, it.difference] }
    assert_equal [658, 950, 960, 100, 510], c.rows.map { it.account.code }
    assert_equal 6, c.unread.size
  end

  test "突き合わせ: 同じ名前の科目が 2 つあれば、名前では決めずに読まなかった行に入れる" do
    @a[758].update!(name: "消耗品費(事業)")
    c = Ledger::TrialBalanceComparison.new(trial, "消耗品費(事業)\t800\n")
    assert_equal [0, ["消耗品費(事業)\t800"]], [c.read_count, c.unread]
  end
end
