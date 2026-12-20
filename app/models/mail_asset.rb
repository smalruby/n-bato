# メールに添付する書類(リソース)。あらかじめ登録して PDF で持つ(見直し第24・25回、docs/adr/0040)。
# 送るときに手元のファイルを直に付ける道は作らない(中身の分からないファイルを送らないため)。
# 画像は Nばとが PDF にする。送ったメールは自分の写しを持つので、ここで消しても送った記録は変わらない。
class MailAsset < ApplicationRecord
  IMAGE_TYPES = %w[image/jpeg image/png].freeze
  SIZE_LIMIT = 5.megabytes

  belongs_to :registrant, class_name: "User", optional: true
  has_one_attached :file

  validates :name, presence: true

  scope :ordered, -> { order(created_at: :desc, id: :desc) }

  def filename = "#{name.delete_suffix(".pdf")}.pdf"

  # 登録する。upload: 画面から来たファイル。中身を見て PDF か画像かを決める(名前や申告の種類は信じない)
  def self.register!(name:, upload:, by:)
    raise ArgumentError, "ファイルを選んでください" unless upload.respond_to?(:read)

    data = upload.read.b
    raise ArgumentError, "ファイルが大きすぎます(5MB まで)" if data.bytesize > SIZE_LIMIT

    type = Marcel::MimeType.for(StringIO.new(data))
    data = image_to_pdf(data, type) if IMAGE_TYPES.include?(type)
    raise ArgumentError, "登録できるのは PDF と画像(JPEG・PNG)です" unless data.start_with?("%PDF-")

    name = name.to_s.strip.presence || File.basename(upload.original_filename.to_s, ".*")
    transaction do
      asset = new(name:, registrant: by)
      asset.file.attach(io: StringIO.new(data), filename: "#{name}.pdf", content_type: "application/pdf", identify: false)
      asset.save!
      Audit.final!("添付する書類「#{name}」を登録した")
      asset
    end
  end

  def discard!
    transaction do
      destroy!
      Audit.final!("添付する書類「#{name}」を消した")
    end
  end

  def self.image_to_pdf(data, type)
    PdfRenderer.render(%(<!DOCTYPE html><meta charset="utf-8"><style>@page{size:A4;margin:10mm}body{margin:0}img{max-width:100%;max-height:270mm}</style>) +
      %(<img src="data:#{type};base64,#{Base64.strict_encode64(data)}">))
  end
  private_class_method :image_to_pdf
end
