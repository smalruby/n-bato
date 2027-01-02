require "test_helper"

# 仕訳帳・現金出納帳・預金出納帳の画面と PDF(#149)
class AccountBooksTest < ActionDispatch::IntegrationTest
  setup do
    import_sample
    ensure_organization
    FiscalPeriod.ensure!
    sign_in
  end

  test "年度の画面の「帳簿」から、どの帳簿も画面と PDF で開ける" do
    get fiscal_year_path(2024)
    books = [fiscal_year_journal_book_path(2024), fiscal_year_cash_book_path(2024, 100), fiscal_year_cash_book_path(2024, 106),
      fiscal_year_ledgers_path(2024), fiscal_year_trial_balance_path(2024)]
    books.each do |path|
      assert_select "a[href=?]", path
      assert_select "a[href=?][target=_blank]", "#{path}.pdf"
    end
    books.each do |path|
      get path
      assert_response :success
      assert_pdf "#{path}.pdf"
      assert_match "counter(pages)", PdfRenderer::Fake.last_html
    end
  end

  test "仕訳帳: 月を切り替え、伝票から仕訳を開ける。取り消した仕訳の番号を書く" do
    entry = JournalEntry.in_fiscal_year(2024).chronological.first
    get fiscal_year_journal_book_path(2024)
    assert_select "table.nb-sheet a[href=?]", journal_entry_path(entry)
    assert_select "td", "4月 計"
    assert_select "td", "合計"

    get fiscal_year_journal_book_path(2024, month: 7)
    assert_select "a[aria-current=page]", "7月"
    assert_match "この期間の仕訳はありません", response.body
    assert_pdf fiscal_year_journal_book_path(2024, month: 7, format: :pdf)
    assert_match "この期間の仕訳はありません", PdfRenderer::Fake.last_html

    wrong = JournalEntry.create!(entry_date: "2024-07-01", amount: 99, debit_account: entry.debit_account, credit_account: entry.credit_account)
    JournalEntry::Cancellation.cancel!(wrong, by: users(:one), reason: "二重に入れた")
    get fiscal_year_journal_book_path(2024, month: 7)
    assert_match "取り消した仕訳 1 件（伝票 #{wrong.slip_number}）", response.body
    get fiscal_year_journal_book_path(2024, month: 13)
    assert_redirected_to fiscal_years_path
  end

  test "出納帳: 年度は前期繰越から次期繰越、月は前月繰越から次月繰越。現金・預金でない科目には無い" do
    get fiscal_year_cash_book_path(2024, 100)
    assert_select "h1", /現金出納帳 現金/
    assert_select "td", "前期繰越"
    assert_select "td", "次期繰越"
    get fiscal_year_cash_book_path(2024, 106, month: 6)
    assert_select "h1", /預金出納帳 普通預金/
    assert_select "td", "前月繰越"
    assert_select "td", "次月繰越"
    get fiscal_year_cash_book_path(2024, 500)
    assert_redirected_to fiscal_year_path(2024)
    follow_redirect!
    assert_match "出納帳はありません", response.body
  end
end
