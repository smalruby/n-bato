# 立替の返金(人ごとの未返金の一覧と、返した記録を作る)。docs/adr/0042
class ReimbursementsController < ApplicationController
  RECENT = 20

  def index
    entries = Voucher::Reimbursement.outstanding_entries.group_by { it.journal_proposal.voucher.payer }
    # まだ記帳していない立替(返せない。理由を出す)
    waiting = Voucher.where(payment_method: "reimbursement", status: %w[pending proposing proposed error]).includes(:payer).order(:issued_on, :id).group_by(&:payer)
    @groups = (entries.keys | waiting.keys).sort_by { [it.name_kana, it.id] }.map { |person| {person:, entries: entries.fetch(person, []), waiting: waiting.fetch(person, [])} }
    cash = Account.named("現金", FiscalYear.current.year)
    @cash_balance = cash && Ledger::Book.new.balance_as_of(cash, Date.current)
    @recent = Voucher::Reimbursement.includes(:person, :items, journal_entry: :cancellation).order(reimbursed_on: :desc, id: :desc).limit(RECENT)
  end

  def create
    person = Person.find(params[:person_id])
    entries = JournalEntry.where(id: params[:entry_ids]).includes(journal_proposal: :voucher).to_a
    reimbursement = Voucher::Reimbursement.reimburse!(person, entries:, payment_method: params[:payment_method].to_s, reimbursed_on: params[:reimbursed_on].presence&.to_date, by: Current.user)
    redirect_to reimbursements_path, notice: "#{person.name}さんに返した記録を付けました(#{entries.size} 件・#{reimbursement.amount.to_fs(:delimited)}円、伝票 #{reimbursement.journal_entry.slip_number})"
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    redirect_to reimbursements_path, alert: e.message
  end
end
