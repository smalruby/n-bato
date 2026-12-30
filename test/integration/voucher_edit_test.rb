require "test_helper"

# 証憑を直しても添付が残ること、AI の作業中で止まったままにならないこと(#139)
class VoucherEditTest < ActionDispatch::IntegrationTest
  setup do
    import_sample
    sign_in
    post vouchers_path, params: {voucher: {kind: "receipt", issued_on: "2025-06-01", description: "ケーブルを買った", files: [upload]}}
    @voucher = Voucher.last
  end

  def upload = fixture_file_upload("receipt.png", "image/png")

  test "編集の画面は、添付を空で送る隠しの欄を持たず、いまの添付を出す" do
    get edit_voucher_path(@voucher)
    assert_select "input[type=file][name='voucher[files][]']", 1
    assert_select "input[type=hidden][name='voucher[files][]']", 0
    assert_confirm_twice voucher_file_path(@voucher, @voucher.files.first), "もう一度押すと、この添付を消します(元に戻せません)"
  end

  test "補足だけを直しても、添付は残る(隠しの空の値が送られても)" do
    perform_enqueued_jobs do
      patch voucher_path(@voucher), params: {voucher: {notes: "③事業です", files: [""]}}
    end
    assert_redirected_to voucher_path(@voucher)
    assert_equal "③事業です", @voucher.reload.notes
    assert_equal 1, @voucher.files.count
    assert_equal file_fixture("receipt.png").binread.b, @voucher.files.first.download
  end

  test "編集で選んだファイルは、いまの添付に足す" do
    before = @voucher.files.first.id
    perform_enqueued_jobs { patch voucher_path(@voucher), params: {voucher: {notes: "裏面", files: ["", upload]}} }
    assert_equal 2, @voucher.reload.files.count
    assert_includes @voucher.files.map(&:id), before
    @voucher.files.each { assert_equal file_fixture("receipt.png").binread.b, it.download }
  end

  test "受け付けない種類のファイルを足そうとすると、理由を出し、いまの添付は残る" do
    bad = Rack::Test::UploadedFile.new(StringIO.new("text"), "text/plain", original_filename: "a.txt")
    patch voucher_path(@voucher), params: {voucher: {files: [bad]}}
    assert_response :unprocessable_content
    assert_match "画像（JPEG・PNG など）か PDF", response.body
    assert_equal 1, Voucher.find(@voucher.id).files.count
  end

  test "添付を 1 件だけ消せて、操作履歴に残る" do
    delete voucher_file_path(@voucher, @voucher.files.first)
    assert_redirected_to edit_voucher_path(@voucher)
    assert_equal 0, Voucher.find(@voucher.id).files.count
    op = AuditOperation.recent.first
    assert_equal ["final", "vouchers"], [op.kind, op.scope]
    assert_match "添付を消した(receipt.png)", op.label
  end

  test "説明の無い証憑の最後の添付と、記帳した証憑の添付は消せない" do
    @voucher.update!(description: "")
    delete voucher_file_path(@voucher, @voucher.files.first)
    assert_match "最後の添付は消せません", flash[:alert]

    @voucher.update!(description: "ケーブル", status: "booked")
    delete voucher_file_path(@voucher, @voucher.files.first)
    assert_match "記帳した証憑の添付は", flash[:alert]
    assert_equal 1, Voucher.find(@voucher.id).files.count
    get edit_voucher_path(@voucher)
    assert_select "button", text: "この添付を消す", count: 0
  end

  test "AI への提案を頼んで登録すると、ジョブが始まる前から待つ表示が出る" do
    with_api_key do
      assert_enqueued_with(job: ProposeJournalEntriesJob) do
        post vouchers_path, params: {propose: "1", voucher: {kind: "receipt", description: "ケーブル"}}
      end
      follow_redirect!
      assert_select ".nb-waiting"
      assert_select "button", text: "AI に仕訳を提案してもらう", count: 0
    end
  end

  test "5 分たっても終わらない作業は、頼み直せる" do
    with_api_key do
      @voucher.request_proposal!
      travel 6.minutes do
        get voucher_path(@voucher)
        assert_select "button", text: "AI に仕訳を提案してもらう"
        @voucher.request_proposal!
        assert_not @voucher.proposing_stalled?
      end
    end
  end

  private

  def with_api_key(&) = with_env("ANTHROPIC_API_KEY" => "test-key", &)
end
