# 書類の台帳(リソース。docs/adr/0041)。押印して出した書類の控えと、法人の大事な書類(通知書・決定通知など)を 1 か所で持つ。
# 押印は Document::Sealing、提出は Document::Delivery、閲覧の記録は Document::View(どれもイベント。消さない)。
# 種類の一覧は法人ごとの設定(Organization#settings["document_kinds"])。無ければ DEFAULT_KINDS。
# 機密(confidential): ライセンスの番号などの値は列に書かず、ファイルと「ありか」だけにする。画面に中身を並べず、開くたびに記録を残す。
class Document < ApplicationRecord
  DEFAULT_KINDS = [
    {"key" => "sealed", "label" => "押印した書類"},
    {"key" => "notice", "label" => "通知書・決定通知"},
    {"key" => "application", "label" => "申請書の控え"},
    {"key" => "certificate", "label" => "認証書・証明書"},
    {"key" => "other", "label" => "そのほか"}
  ].freeze
  FILE_TYPES = %w[image/jpeg image/png image/webp application/pdf].freeze
  FILE_SIZE_LIMIT = 20.megabytes
  FIELDS = %w[kind title issuer issued_on number fiscal_year physical_location confidential purpose usage procedure_kind original_document_id].freeze

  has_many_attached :files
  belongs_to :registrant, class_name: "User", optional: true
  # もとの書類(決定通知なら、その申請書の控え)
  belongs_to :original_document, class_name: "Document", optional: true
  has_many :following_documents, class_name: "Document", foreign_key: :original_document_id, dependent: :restrict_with_error, inverse_of: :original_document
  has_many :sealings, -> { order(:id) }, class_name: "Document::Sealing", dependent: :restrict_with_error
  has_many :delivery_items, class_name: "Document::DeliveryItem", dependent: :restrict_with_error
  has_many :deliveries, -> { order(:delivered_on, :id) }, through: :delivery_items
  has_many :views, -> { order(viewed_at: :desc, id: :desc) }, class_name: "Document::View", dependent: :restrict_with_error

  normalizes :procedure_kind, with: -> { it.presence }

  validates :title, presence: true
  validates :fiscal_year, numericality: {only_integer: true}, allow_nil: true
  validates :procedure_kind, inclusion: {in: -> { ProcedureDefinition.all.keys }}, allow_nil: true
  validate :kind_is_known
  validate { errors.add(:original_document_id, "に、この書類自身は選べません") if original_document_id && original_document_id == id }

  scope :ordered, -> { order(Arel.sql("COALESCE(documents.issued_on, DATE(documents.created_at)) DESC"), id: :desc) }
  scope :of_kind, ->(kind) { kind.present? ? where(kind:) : all }
  scope :matching, ->(word) {
    next all if word.blank?

    like = "%#{sanitize_sql_like(word.strip)}%"
    where("documents.title LIKE :like OR documents.issuer LIKE :like OR documents.number LIKE :like", like:)
  }

  def self.kinds = Organization.current.settings.to_h["document_kinds"].presence || DEFAULT_KINDS
  def self.kind_label(key) = kinds.find { it["key"] == key }&.fetch("label", nil) || key

  # 登録する。uploads: 画面から来たファイルか、read と original_filename に答えるもの(1 ページ 1 枚の写真なら順に)。
  # ファイルは書く前に確かめる(だめなときに、書類だけが残らないように)
  def self.register!(attributes, uploads:, by:)
    checked = check_files!(uploads)
    transaction do
      document = create!(attributes.to_h.merge(registrant: by))
      document.files.attach(checked) if checked.any?
      Audit.final!("書類「#{document.audit_title}」を登録した")
      document
    end
  end

  # 欄を直す(自動保存)。直せないときは false を返し、errors に理由が入る
  def revise(attributes)
    assign_attributes(attributes)
    Audit.label!("書類「#{audit_title}」を直した")
    save
  end

  def add_files!(uploads)
    checked = self.class.check_files!(uploads)
    raise ArgumentError, "ファイルを選んでください" if checked.empty?

    transaction do
      files.attach(checked)
      Audit.final!("書類「#{audit_title}」にファイルを #{checked.size} 件足した")
    end
  end

  # 中身を見て種類を決める(名前や申告の種類は信じない)
  def self.check_files!(uploads)
    Array(uploads).select { it.respond_to?(:read) }.map do |upload|
      data = upload.read.b
      name = File.basename(upload.original_filename.to_s)
      raise ArgumentError, "「#{name}」が大きすぎます(#{FILE_SIZE_LIMIT / 1.megabyte}MB まで)" if data.bytesize > FILE_SIZE_LIMIT

      type = Marcel::MimeType.for(StringIO.new(data))
      raise ArgumentError, "「#{name}」は登録できません。PDF か画像(JPEG・PNG・WebP)にしてください" unless FILE_TYPES.include?(type)

      {io: StringIO.new(data), filename: name, content_type: type, identify: false}
    end
  end

  # 間違えて登録したものを消す。押印・提出・閲覧の記録があれば消せない
  def discard!
    title = audit_title
    transaction do
      raise ArgumentError, "押印・提出・閲覧の記録か、つながる書類があるので消せません" unless destroy

      Audit.final!("書類「#{title}」を消した")
    end
  end

  def kind_label = self.class.kind_label(kind)

  # 操作履歴に出す名前。機密の書類は、名前も出さない
  def audit_title = confidential? ? "機密の書類 ##{id}" : title

  # その人が押した書類
  def self.sealed_by(person) = where(id: Document::Sealing.where(person_id: person.id).select(:document_id))

  # 押印者に見せてよい書類: 本人が押した書類と、同じ提出に入れた、だれも押していない添付。
  # 同じ提出でも、ほかの人だけが押した書類と、機密の書類は見せない(理事長の決定。#117)。
  # 種類が「押印した書類」なのに押印の記録がまだ無いものは、記録の途中とみて添付に数えない(ほかの人が押した書類かもしれないため)
  def self.visible_to(person)
    own = sealed_by(person).select(:id)
    deliveries = Document::DeliveryItem.where(document_id: own).select(:delivery_id)
    attachments = Document::DeliveryItem.where(delivery_id: deliveries).where.not(document_id: Document::Sealing.select(:document_id)).select(:document_id)
    where(id: own).or(where(id: attachments).where.not(kind: "sealed")).where(confidential: false)
  end

  # 同じ手続きの、前の回の控え(いちばん新しい年度のもの)
  def self.previous_for(run)
    past = where(procedure_kind: run.kind).where(fiscal_year: ...run.period)
    past.where(fiscal_year: past.maximum(:fiscal_year)).ordered
  end

  private

  def kind_is_known
    errors.add(:kind, "は一覧から選んでください") unless self.class.kinds.any? { it["key"] == kind }
  end
end
