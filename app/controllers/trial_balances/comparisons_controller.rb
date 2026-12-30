# 会計王の試算表との突き合わせ。貼ったものは保存せず、比べた結果を試算表の画面に出す
class TrialBalances::ComparisonsController < TrialBalancesController
  def create
    @pasted = params[:pasted].to_s
    @comparison = Ledger::TrialBalanceComparison.new(@trial, @pasted)
    render "trial_balances/show"
  end
end
