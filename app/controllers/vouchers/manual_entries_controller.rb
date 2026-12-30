# 証憑から、人が自分で仕訳を入れて記帳する(AI の提案を使わないとき。#140)。docs/adr/0042
class Vouchers::ManualEntriesController < ApplicationController
  before_action { @voucher = Voucher.find(params[:voucher_id]) }

  def new
    return redirect_to(@voucher, alert: "この証憑はもう記帳してあります") if @voucher.booked?

    date = @voucher.issued_on || Date.current
    @entry = JournalEntry.new(@voucher.apply_rules("entry_date" => date).merge("amount" => @voucher.amount, "summary" => @voucher.description.to_s.lines.first.to_s.strip))
    @entry.debit_department ||= department(date)
  end

  def create
    return redirect_to(@voucher, alert: "この証憑はもう記帳してあります") if @voucher.booked?

    @entry = JournalEntry.new(entry_params)
    entry = @voucher.book_manually!(by: Current.user, reason: params[:reason], **entry_params.to_h.symbolize_keys).journal_entry
    redirect_to @voucher, notice: "記帳しました(伝票 #{entry.slip_number})"
  rescue ArgumentError => e
    @errors = [e.message]
    render :new, status: :unprocessable_content
  rescue ActiveRecord::RecordInvalid => e
    @errors = e.record.errors.full_messages
    render :new, status: :unprocessable_content
  end

  private

  def audit_scope = "vouchers"
  def entry_params = params.require(:journal_entry).permit(*JournalProposal::ENTRY_FIELDS)
  def department(date) = @voucher.department_code && Department.in_year(FiscalYear.for(date).year).find_by(code: @voucher.department_code)
end
