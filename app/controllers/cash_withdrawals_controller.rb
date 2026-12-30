# 口座から現金を引き出した仕訳を入れる(返金の現金が足りないとき。#140)
class CashWithdrawalsController < ApplicationController
  def create
    entry = JournalEntry.record_cash_withdrawal!(amount: params[:amount].to_s.delete(","), on: params[:withdrawn_on].presence&.to_date, by: Current.user)
    redirect_to reimbursements_path, notice: "引き出しを記帳しました(現金 / 普通預金 #{entry.amount.to_fs(:delimited)}円、伝票 #{entry.slip_number})"
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    redirect_to reimbursements_path, alert: e.message
  end
end
