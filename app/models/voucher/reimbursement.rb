# 立替の返金(イベント。日付は reimbursed_on)。docs/adr/0042
# 1 人の立替を何件かまとめて返し、仕訳(未払金 / 現金・普通預金)を 1 件作る。返した立替の仕訳は Voucher::ReimbursementItem で結ぶ。
# 間違えたときは、返金の仕訳を取り消す(JournalEntry::Cancellation)。取り消すと、入っていた立替は未返金に戻る。
class Voucher::Reimbursement < ApplicationRecord
  include EventRecord

  event_of :reimbursed_on, entry: :reimburse!

  PAYMENT_METHODS = {"cash" => "現金で", "bank" => "振込で"}.freeze

  belongs_to :person
  belongs_to :journal_entry
  belongs_to :recorder, class_name: "User", optional: true
  has_many :items, class_name: "Voucher::ReimbursementItem", dependent: :restrict_with_error
  has_many :entries, through: :items, source: :journal_entry

  validates :payment_method, inclusion: {in: PAYMENT_METHODS.keys}

  # 仕訳を取り消していない返金
  scope :active, -> { where(journal_entry_id: JournalEntry.active.select(:id)) }

  # まだ返していない立替の仕訳(記帳した立替の証憑の仕訳のうち、貸方が未払金のもの)。年度をまたいで数える
  def self.outstanding_entries
    vouchers = Voucher.where(payment_method: "reimbursement")
    approvals = JournalProposal::Approval.where(journal_proposal_id: JournalProposal.where(voucher: vouchers).select(:id))
    JournalEntry.active.where(id: approvals.select(:journal_entry_id))
      .where.not(id: Voucher::ReimbursementItem.where(reimbursement_id: active.select(:id)).select(:journal_entry_id))
      .includes(:debit_account, :credit_account, :debit_department, journal_proposal: {voucher: :payer})
      .chronological.select { it.credit_account.display_name == Voucher::PAYABLE }
  end

  # 返す(作る入口)。entries は未返金の仕訳
  def self.reimburse!(person, entries:, payment_method:, reimbursed_on:, by:)
    raise ArgumentError, "返す立替を選んでください" if entries.empty?
    raise ArgumentError, "返した日を入れてください" if reimbursed_on.blank?
    raise ArgumentError, "返し方を選んでください" unless PAYMENT_METHODS.key?(payment_method)
    raise ArgumentError, "返した日が先の日付です。返してから記録してください" if reimbursed_on > Date.current

    transaction do
      open_ids = outstanding_entries.select { it.journal_proposal.voucher.payer_id == person.id }.map(&:id)
      raise ArgumentError, "返金済みか、#{person.name}さんの立替でないものが入っています。画面を読み込み直してください" if (entries.map(&:id) - open_ids).any?

      latest = entries.map(&:entry_date).max
      raise ArgumentError, "返した日が、買った日(#{latest.strftime("%Y/%m/%d")})より前です" if reimbursed_on < latest

      reimbursement = create!(person:, payment_method:, reimbursed_on:, recorder: by, journal_entry: repayment_entry(person, entries, payment_method, reimbursed_on, by))
      entries.each { reimbursement.items.create!(journal_entry: it) }
      Audit.final!("立替を返した(#{person.name}さん・#{entries.size} 件・#{reimbursement.amount.to_fs(:delimited)}円)")
      reimbursement
    end
  end

  def self.repayment_entry(person, entries, payment_method, date, by)
    year = FiscalPeriod.open_year_for!(date)
    voucher_ids = entries.map { it.journal_proposal.voucher_id }.uniq
    JournalEntry.create!(entry_date: date, amount: entries.sum(&:amount),
      debit_account: Account.named!(Voucher::PAYABLE, year), credit_account: Account.named!(Voucher::CREDIT_ACCOUNTS.fetch(payment_method), year),
      summary: "立替金を返した", sub_summary: "#{person.name} #{entries.size}件",
      memo: "証憑 #{voucher_ids.map { "##{it}" }.join("・")} の立替の返金", approved_by: by, approved_at: Time.current)
  end
  private_class_method :repayment_entry

  def amount = journal_entry.amount
  def payment_label = PAYMENT_METHODS.fetch(payment_method)
end
