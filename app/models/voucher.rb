# 証憑(領収書・レシート・通帳の写し・メモなど)。AI がこれを読んで仕訳を提案する。
class Voucher < ApplicationRecord
  KINDS = {"receipt" => "領収書・レシート", "bank" => "通帳・入出金明細", "invoice" => "請求書", "memo" => "メモ（証憑なし）"}.freeze
  STATUSES = {"pending" => "未処理", "proposing" => "AI が作業中", "proposed" => "提案あり（要確認）",
              "booked" => "記帳済み", "error" => "AI エラー", "rejected" => "記帳しない"}.freeze
  ACCEPTED_TYPES = %w[image/jpeg image/png image/gif image/webp application/pdf].freeze

  # 支払い方(#140、docs/adr/0042)。ほとんどが立替なので、登録の画面の既定は立替。空は、入金など支払いでないもの
  PAYMENT_METHODS = {"reimbursement" => "立替(だれかが自分のお金で払った)", "cash" => "法人の現金", "bank" => "法人の口座",
                     "unpaid" => "まだ払っていない", "" => "決めない(入金など)"}.freeze
  PAYABLE = "未払金".freeze
  # 支払い方から決まる貸方の科目。AI が別の科目を返しても、こちらを使う
  CREDIT_ACCOUNTS = {"reimbursement" => PAYABLE, "unpaid" => PAYABLE, "cash" => "現金", "bank" => "普通預金"}.freeze

  belongs_to :payer, class_name: "Person", optional: true # 立て替えた人
  has_many_attached :files
  has_many :journal_proposals, dependent: :restrict_with_error # 提案はイベントなので消さない

  validates :kind, inclusion: {in: KINDS.keys}
  validates :status, inclusion: {in: STATUSES.keys}
  validates :payment_method, inclusion: {in: PAYMENT_METHODS.keys}
  before_validation { self.payer = nil unless reimbursement? }
  validate { errors.add(:payer, "を選んでください(だれが立て替えたか)") if reimbursement? && payer.nil? }
  validate :payment_must_not_change_after_booking, on: :update
  validate :files_must_be_supported
  validate { errors.add(:base, "ファイルか説明のどちらかを入れてください") if description.blank? && !files.attached? }

  scope :recent, -> { order(created_at: :desc) }

  def kind_label = KINDS[kind]
  def status_label = STATUSES[status]
  def reimbursement? = payment_method == "reimbursement"
  def booked? = status == "booked"

  # 支払い方のひとこと(「立替: ○○さん」)。決めていなければ nil
  def payment_label
    return if payment_method.blank?

    reimbursement? ? "立替: #{payer&.name}さん" : PAYMENT_METHODS[payment_method]
  end

  # 人が決めたこと(支払い方・部門)を、仕訳の内容に当てる。AI の答えより優先する。科目がその年度に無ければ nil にして、人に選んでもらう
  def apply_rules(attrs)
    year = attrs["entry_date"] && FiscalYear.for(attrs["entry_date"].to_date).year
    if (name = CREDIT_ACCOUNTS[payment_method])
      attrs = attrs.merge("credit_account_id" => Account.named(name, year)&.id, "credit_department_id" => nil)
    end
    if department_code && Account.find_by(id: attrs["debit_account_id"])&.activity?
      attrs = attrs.merge("debit_department_id" => Department.in_year(year).find_by(code: department_code)&.id)
    end
    attrs
  end

  # 人が自分で仕訳を入れて記帳する(AI が使えないとき・AI の提案を使わないとき)。
  # 人が作った提案をその場で承認したことにするので、証憑とのつながり・取消のあとの出し直しは AI の提案と同じになる
  def book_manually!(by:, reason: nil, **entry)
    raise ArgumentError, "この証憑はもう記帳してあります" if booked?

    # 途中で断ったとき(締めた年度の理由が無いなど)に、前の提案の取り下げだけが残らないように、丸ごと取り消す
    transaction(requires_new: true) do
      open_proposals.each { JournalProposal::Withdrawal.withdraw!(it) }
      proposal = JournalProposal.propose!(voucher: self, model: JournalProposal::MANUAL, confidence: "high", rationale: "人が入力した", **entry)
      JournalProposal::Approval.approve!(proposal, by:, entry:, reason:) # 人が選んだ科目・部門は、支払い方の決まりより優先する
    end
  end

  # 同じ日付・金額の証憑(二重に登録したかもしれないもの)
  def possible_duplicates
    return Voucher.none if issued_on.nil? || amount.nil?

    Voucher.where(issued_on:, amount:).where.not(id:).where.not(status: "rejected").order(:id)
  end

  def open_proposals = journal_proposals.pending

  # 消せないときの理由(BlockedReason)。消せるなら nil。証憑の画面と、消そうとして断るときの文で使う。
  def destroy_blocked_reason
    return unless (count = journal_proposals.count).positive?

    BlockedReason.new(title: "この証憑は消せません", reason: "AI の提案は記録として残すので、提案のある証憑は消せません。",
      what: "AI の仕訳の提案が #{count} 件あります", link_label: "提案を見る", link_target: "#proposals",
      alternative: ("代わりに: 記帳しないときは「記帳しない」を押してください。" unless status.in?(%w[booked rejected])))
  end

  # 証憑は長いイベント(docs/data-model.md)。いまの状態(status)を書き換えてよいのは、詳細のイベントの作る入口だけ。
  # AI の作業中・エラー・記帳しない は、提案のイベントからは決まらない状態なので、そのまま残す。
  MANUAL_STATUSES = %w[proposing error rejected].freeze

  # 提案のイベント(承認・却下・取り下げ)と仕訳の取消から決まる、いまの状態(取り消した仕訳の承認は「記帳済み」に数えない)
  def derived_status
    return status if status.in?(MANUAL_STATUSES)

    if journal_proposals.pending.exists? then "proposed"
    elsif journal_proposals.approved.joins(:journal_entry).merge(JournalEntry.active).exists? then "booked"
    else "pending"
    end
  end

  # reset: AI のエラー・記帳しない を解いてから決める(記帳したとき)
  def advance_status!(reset: false)
    self.status = "pending" if reset
    update!(status: derived_status)
  end

  # AI の作業がこの時間より長いときは、途中で止まった(サーバーの入れ替えなど)とみなして、頼み直せるようにする。
  # 画面の待つ表示が止まる時間(5 分)と同じ。
  PROPOSING_LIMIT = 5.minutes

  # AI に仕訳の提案を頼む。ジョブが始まる前に画面が出ても待つ表示が出るように、先に「AI が作業中」にする(#139)
  def request_proposal!
    update!(status: "proposing", ai_error: nil)
    touch # 頼み直しのとき、待ち始めた時刻を新しくする
    ProposeJournalEntriesJob.perform_later(self)
  end

  def proposing? = status == "proposing"
  def proposing_stalled? = proposing? && updated_at < PROPOSING_LIMIT.ago
  def proposal_requestable? = !status.in?(%w[booked proposing]) || proposing_stalled?

  # 添付を 1 件消す(間違えて付けたとき)。証憑の中身(ファイルか説明)が無くなるときと、記帳したあとは消さない。
  def remove_file!(file)
    raise ArgumentError, "記帳した証憑の添付は、記録として残すので消せません" if status == "booked"
    raise ArgumentError, "説明が無いので、最後の添付は消せません。先に説明を書くか、正しい添付を足してください" if files.one? && description.blank?

    Audit.final!("証憑 ##{id} の添付を消した(#{file.filename})")
    Audit.current_operation # 添付は操作履歴の変更に残らないので、操作だけを残す
    file.purge_later
  end

  private

  # 記帳したあとに支払い方を変えると、できた仕訳の貸方と合わなくなる(決めていなかったものを決めるのはよい)
  def payment_must_not_change_after_booking
    return unless status_in_database == "booked" && payment_method_in_database.present?

    errors.add(:base, "記帳した証憑の支払い方は変えられません。仕訳を取り消してから直してください") if payment_method_changed? || payer_id_changed?
  end

  def files_must_be_supported
    files.each do |file|
      errors.add(:files, "は画像（JPEG・PNG など）か PDF にしてください") unless ACCEPTED_TYPES.include?(file.content_type)
    end
  end
end
