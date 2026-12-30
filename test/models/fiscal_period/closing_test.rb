require "test_helper"

# 年度を締めた・締めを解いた(イベント。docs/adr/0043)
class FiscalPeriod::ClosingTest < ActiveSupport::TestCase
  setup do
    @p24, @p25 = [2024, 2025].map { FiscalPeriod.create!(year: it) }
    @user = users(:one)
  end

  test "締める・解く・締め直すと、記録が順に残る" do
    closing = FiscalPeriod::Closing.close!(@p24, by: @user, on: Date.new(2026, 6, 1))
    assert_equal [@user, Date.new(2026, 6, 1), 2024], [closing.closer, @p24.closed_on, closing.audit_fiscal_year]
    reopening = FiscalPeriod::Reopening.reopen!(@p24, reason: " 架空の誤り ", by: @user)
    assert_equal [closing, "架空の誤り", 2024], [reopening.closing, reopening.reason, reopening.audit_fiscal_year]
    assert @p24.reopened?
    assert_equal :open, @p24.state

    FiscalPeriod::Closing.close!(@p24, by: @user)
    assert @p24.closed?
    assert_not @p24.reopened?
    assert_equal 2, @p24.closings.count
  end

  test "締めてある年度は締められず、締めていない年度は解けず、古い順に締める" do
    assert_match "2024年度", assert_raises(ArgumentError) { FiscalPeriod::Closing.close!(@p25) }.message
    assert_match "締めていません", assert_raises(ArgumentError) { FiscalPeriod::Reopening.reopen!(@p24, reason: "架空", by: @user) }.message
    FiscalPeriod::Closing.close!(@p24)
    assert_match "もう締めてあります", assert_raises(ArgumentError) { FiscalPeriod::Closing.close!(FiscalPeriod.for(2024)) }.message
    assert_match "理由を書いてください", assert_raises(ArgumentError) { FiscalPeriod::Reopening.reopen!(@p24, reason: " ", by: @user) }.message
  end

  test "締めを解いたあとに仕訳を取り消したことも、直したことに数える" do
    cash, gift = [[100, "現金"], [510, "受取寄付金"]].map { |code, name| Account.create!(fiscal_year: 2024, code:, name:) }
    entry = JournalEntry.create!(entry_date: Date.new(2024, 6, 1), debit_account: cash, credit_account: gift, amount: 3000)
    since = 1.minute.from_now
    assert_not @p24.changed_since?(since)
    JournalEntry::Cancellation.cancel!(entry, by: @user, reason: "架空の誤り", at: since + 1.minute)
    assert @p24.changed_since?(since)
  end

  test "照合: 解いていない締めが 2 つあれば知らせる" do
    2.times { FiscalPeriod::Closing.create!(fiscal_period: @p24, closed_on: Date.current, closed_at: Time.current) }
    assert_includes ModelVerification.mismatches, "2024年度: 解いていない締めが 2 つある"
  end
end
