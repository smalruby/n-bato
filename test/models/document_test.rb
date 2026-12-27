require "test_helper"

# 書類の台帳(#117)
class DocumentTest < ActiveSupport::TestCase
  setup do
    Organization.first || Organization.create!(name: "テスト法人", first_fiscal_year: 2023)
    @mine = Person.create!(name: "会員　花子", address: "テスト市見本町1", email: "hanako@example.com")
    @other = Person.create!(name: "会員　次郎", address: "テスト市見本町2", email: "taro@example.com")
    @user = users(:one)
    @doc = Document.create!(kind: "sealed", title: "議事録(見本)", purpose: "見本の目的")
  end

  test "種類は一覧にあるものだけ。法人の設定で変えられる" do
    assert_not Document.new(kind: "nothing", title: "x").valid?
    assert_equal "押印した書類", @doc.kind_label
    Organization.current.update!(settings: {"document_kinds" => [{"key" => "x", "label" => "見本の種類"}]})
    assert Document.new(kind: "x", title: "x").valid?
    assert_equal "見本の種類", Document.kind_label("x")
    assert_equal "zzz", Document.kind_label("zzz")
  end

  test "押印は書類 × 人で 1 つ。印の種類は選べるものだけ" do
    sealing = Document::Sealing.record!(@doc, person: @mine, seal_kind: "registered", sealed_on: Date.new(2026, 12, 1), by: @user)
    assert_equal "届出印", sealing.seal_kind_label
    assert_raises(ArgumentError) { Document::Sealing.record!(@doc, person: @mine, seal_kind: "registered") }
    assert_raises(ArgumentError) { Document::Sealing.record!(@doc, person: @other, seal_kind: "none") }
  end

  test "押印者に見せる範囲は、本人が押した書類と同じ提出の添付。機密は見せない" do
    attachment = Document.create!(kind: "other", title: "添付(見本)")
    secret = Document.create!(kind: "other", title: "機密(見本)", confidential: true)
    unrelated = Document.create!(kind: "sealed", title: "ほかの人の書類")
    Document::Sealing.record!(@doc, person: @mine, seal_kind: "personal")
    Document::Sealing.record!(unrelated, person: @other, seal_kind: "personal")
    Document::Delivery.record!(documents: [@doc, attachment, secret], delivered_on: Date.new(2026, 12, 2), destination_name: "見本の窓口")
    assert_equal [@doc, attachment].sort_by(&:id), Document.visible_to(@mine).to_a.sort_by(&:id)
    # 同じ提出でも、ほかの人だけが押した書類は見せない
    theirs = Document.create!(kind: "sealed", title: "同じ提出の、ほかの人の書類")
    Document::Sealing.record!(theirs, person: @other, seal_kind: "personal")
    Document::Delivery.record!(documents: [@doc, theirs], delivered_on: Date.new(2026, 12, 3), destination_name: "見本の窓口")
    assert_not_includes Document.visible_to(@mine), theirs
    # 押印した書類なのに押印の記録がまだ無いものは、添付として見せない
    pending = Document.create!(kind: "sealed", title: "押印の記録の前の書類")
    Document::Delivery.record!(documents: [@doc, pending], delivered_on: Date.new(2026, 12, 4), destination_name: "見本の窓口")
    assert_not_includes Document.visible_to(@mine), pending
    assert_equal [unrelated, theirs].map(&:id).sort, Document.visible_to(@other).where(kind: "sealed").ids.sort
  end

  test "提出は書類・日・出した先が要り、提出先か名前のどちらかで出し先を示す" do
    assert_raises(ArgumentError) { Document::Delivery.record!(documents: [], delivered_on: Date.current, destination_name: "x") }
    assert_raises(ArgumentError) { Document::Delivery.record!(documents: [@doc], delivered_on: nil, destination_name: "x") }
    assert_raises(ArgumentError) { Document::Delivery.record!(documents: [@doc], delivered_on: Date.current) }
    dest = FilingDestination.create!(kind: "registry", name: "見本の法務局")
    d = Document::Delivery.record!(documents: [@doc], delivered_on: Date.current, filing_destination: dest, receipt_number: "000", by: @user)
    assert_equal "見本の法務局", d.destination_label
    assert_equal [@doc], d.documents.to_a
    assert_equal [d], @doc.deliveries.to_a
    assert_equal "(出した先が未設定)", Document::Delivery.new.destination_label
  end

  test "閲覧の記録は、見た人が要る" do
    assert_raises(ArgumentError) { Document::View.record!(@doc) }
    link = PersonalLink.issue!(@mine)
    view = Document::View.record!(@doc, person: @mine, personal_link: link)
    assert_equal [view], @doc.views.to_a
    assert Document::View.record!(@doc, viewer: @user).persisted?
  end

  test "一覧は日付の新しい順で、種類で絞れる" do
    old = Document.create!(kind: "notice", title: "古い", issued_on: Date.new(2020, 1, 1))
    assert_equal [@doc], Document.of_kind("sealed").to_a
    assert_includes Document.ordered.to_a, old
    assert_equal 2, Document.of_kind(nil).count
  end

  test "前の回の控えは、同じ手続きの、いちばん新しい前の年度のもの" do
    older = Document.create!(kind: "application", title: "2 年前", procedure_kind: "annual_report", fiscal_year: 2023)
    last = Document.create!(kind: "application", title: "前の年", procedure_kind: "annual_report", fiscal_year: 2024)
    Document.create!(kind: "application", title: "今年", procedure_kind: "annual_report", fiscal_year: 2025)
    run = ProcedureRun.start!(kind: "annual_report", period: 2025)
    assert_equal [last], Document.previous_for(run).to_a
    assert_not_includes Document.previous_for(run), older
    assert_not Document.new(kind: "other", title: "x", procedure_kind: "nothing").valid?
  end

  test "自分自身は、もとの書類に選べない" do
    @doc.original_document_id = @doc.id
    assert_not @doc.valid?
  end

  test "機密の書類は、操作履歴に名前を出さない" do
    secret = Document.register!({kind: "other", title: "番号の通知書", confidential: true}, uploads: nil, by: @user)
    assert_equal "機密の書類 ##{secret.id}", secret.audit_title
    assert_not AuditOperation.exists?(["label LIKE ?", "%番号の通知書%"])
  end
end
