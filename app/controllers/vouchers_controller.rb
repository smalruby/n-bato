class VouchersController < ApplicationController
  before_action :set_voucher, only: %i[show edit update destroy propose reject]

  def index
    # 操作している年度の証憑(日付の無いものはどの年度にも出す)
    @vouchers = Voucher.recent.includes(:journal_proposals, :payer).with_attached_files.where(issued_on: [nil, FiscalYear.new(Current.working_year).range])
    @ai_ready = Bookkeeper::Client.configured?
    @outstanding = Voucher::Reimbursement.outstanding_entries
  end

  def show
    @proposals = @voucher.journal_proposals.includes(:debit_account, :credit_account, :debit_department, :credit_department).order(:id)
    @ai_ready = Bookkeeper::Client.configured?
    @duplicates = @voucher.possible_duplicates
  end

  # ほとんどが立替なので、立替・ログインしている人を既定にする。日付は AI が読むので空(今日を入れると、買った日とずれたまま AI に渡る。#140)
  def new
    @voucher = Voucher.new(kind: "receipt", payment_method: "reimbursement", payer: Current.user.person)
  end

  def create
    @voucher = Voucher.new(voucher_params)
    if @voucher.save
      Current.user.update!(person: @voucher.payer) if params[:payer_is_me] == "1" && @voucher.payer
      @voucher.request_proposal! if Bookkeeper::Client.configured? && params[:propose] == "1"
      redirect_to @voucher, notice: "証憑を登録しました"
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    attrs = voucher_params
    added = Array(attrs.delete(:files)).compact_blank
    # 添付は足すだけ(files= は前の添付を置き換えて消してしまう。#139)。消すのは Vouchers::FilesController#destroy
    attrs[:files] = @voucher.files.map(&:signed_id) + added if added.any?
    if @voucher.update(attrs)
      redirect_to @voucher, notice: "証憑を更新しました"
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    if (blocked = @voucher.destroy_blocked_reason)
      redirect_to @voucher, alert: blocked.message
    else
      @voucher.destroy!
      redirect_to vouchers_path, notice: "証憑を削除しました"
    end
  end

  def propose
    @voucher.request_proposal!
    redirect_to @voucher, notice: "AI に仕訳の提案を頼みました。できるまで、この画面を自動で読み込み直します"
  end

  def reject
    @voucher.update!(status: "rejected")
    redirect_to @voucher, notice: "この証憑は記帳しないことにしました"
  end

  private

  def set_voucher = @voucher = Voucher.find(params[:id])

  def voucher_params
    params.require(:voucher).permit(:kind, :issued_on, :amount, :description, :notes, :payment_method, :payer_id, :department_code, files: [])
  end
end
