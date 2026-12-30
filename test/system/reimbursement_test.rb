require "application_system_test_case"

# 立替の登録 → 記帳 → 引き出し → まとめて返金 → 未払金 0(#140 の終わりの条件)。スマホの幅で通す。
# AI は偽物(FakeClaudeApi)。提案のジョブは、テストの中で流す。
class ReimbursementSystemTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup do
    page.driver.with_playwright_page { it.set_viewport_size(width: 390, height: 844) }
    sign_in_as_ai
  end

  def shot(name)
    dir = ENV["SHOT_DIR"] or return
    page.driver.with_playwright_page { it.screenshot(path: File.join(dir, "#{name}.png"), fullPage: true) }
  end

  def payable = Ledger::Book.new.balance_as_of(Account.named("未払金", FiscalYear.current.year), Date.current)

  def answer
    bought = [Date.current - 3, FiscalYear.current.starts_on].max
    {entries: [{entry_date: bought.iso8601, debit_account_code: 658, debit_department_code: 111, credit_account_code: 100, credit_department_code: 0,
                amount: 600_000, summary: "消耗品を買った", sub_summary: "見本の机", rationale: "工作教室で使う机のため", confidence: "high"}], questions: []}
  end

  test "写真とひとことで登録し、1 回で記帳し、引き出して、まとめて返すと、未払金が 0 になる" do
    with_fake_claude(answer) do
      visit root_path
      click_on "立替を登録"
      attach_file "レシートの写真(PDF でも。いくつでも)", file_fixture("receipt.png")
      assert_text "1 件を選びました"
      fill_in "何に使ったか(ひとことで)", with: "工作教室の机"
      select vice, from: "だれが立て替えたか"
      check "これは私です(次から最初に選んでおく)"
      assert_equal 0, horizontal_overflow
      shot "1-new"
      click_on "登録する"
      assert_selector ".nb-waiting"
      perform_enqueued_jobs
      click_on "いま読み込み直す"

      assert_selector ".nb-voucher-headline", text: "見本の机 600,000 円"
      assert_text "立替: #{vice}さん"
      assert_no_selector "select[name='journal_proposal[debit_account_id]']" # 「直す」を開くまで出さない
      assert_equal 0, horizontal_overflow
      shot "2-confirm"
      click_on "記帳する"
      assert_text "未返金"
      assert_equal "未払金", JournalEntry.order(:id).last.credit_account.display_name
    end

    click_on "立替の返金へ"
    assert_text "まだ記帳していないので、返金に進めないもの"
    assert_text "円足りません"
    assert_equal 0, horizontal_overflow
    shot "3-reimburse"
    click_on "引き出しを記帳する"
    assert_text "引き出しを記帳しました"
    assert_no_text "円足りません"

    # チェックを外すと合計が変わる
    total = find("[data-check-total-target=total]").text
    first("input[name='entry_ids[]']").uncheck
    assert_no_selector "[data-check-total-target=total]", text: /\A#{total}\z/
    first("input[name='entry_ids[]']").check
    assert_selector "[data-check-total-target=total]", text: /\A#{total}\z/

    click_on "返した"
    assert_text "#{vice}さんに返した記録を付けました"
    assert_equal 0, payable
    shot "4-done"

    visit new_voucher_path # 次からは自分が選ばれている
    assert_equal vice, find("select[name='voucher[payer_id]'] option:checked").text
    select "法人の現金", from: "支払い方"
    assert_no_selector "select[name='voucher[payer_id]']"
  end

  test "大きい写真は、送る前に縮める" do
    visit new_voucher_path
    # 欄の動き(Stimulus)がつながるのを待つ
    page.document.synchronize { evaluate_script("!!window.Stimulus?.controllers.some(c => c.identifier === 'photo-shrink')") or raise Capybara::ExpectationNotMet, "つながっていない" }
    # 4000×1000 の写真をブラウザの中で作って選ぶ
    execute_script(<<~JS)
      const canvas = document.createElement("canvas"); canvas.width = 4000; canvas.height = 1000
      canvas.toBlob((blob) => {
        const t = new DataTransfer(); t.items.add(new File([blob], "big.png", { type: "image/png" }))
        const input = document.querySelector("input[type=file][name='voucher[files][]']")
        input.files = t.files; input.dispatchEvent(new Event("change", { bubbles: true }))
      })
    JS
    assert_text "大きい写真は縮めました"
    fill_in "何に使ったか(ひとことで)", with: "大きい写真"
    select vice, from: "だれが立て替えたか"
    click_on "登録する"
    assert_text "証憑を登録しました"
    assert_selector "img[src*='/files/']"
    page.document.synchronize { evaluate_script("document.querySelector(\"img[src*='/files/']\").naturalWidth") == 3000 or raise Capybara::ExpectationNotMet, "縮んでいない" }
    assert_equal "image/jpeg", Voucher.last.files.first.content_type
  end
end
