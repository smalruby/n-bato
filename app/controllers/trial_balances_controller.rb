# 合計残高試算表(年度のまとめ・月ごと)。会計(年度)の画面から開く
class TrialBalancesController < ApplicationController
  include AccountBookPage

  before_action { @trial = Ledger::TrialBalance.new(@statement, month: @period.month) }

  def show = respond_with_book("合計残高試算表", "trial-balance")
end
