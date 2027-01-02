# 現金出納帳・預金出納帳(科目ごとに、年度のまとめ・月ごと)。監査で見せ、印刷して保存する(#149)
class CashBooksController < ApplicationController
  include AccountBookPage

  def show
    account = Account.in_year(@fiscal_year.year).find_by!(code: params[:account_code])
    return redirect_to(fiscal_year_path(@fiscal_year.year), alert: "#{account.display_name}は現金・預金の科目ではないので、出納帳はありません。元帳を見てください") unless account.cash_or_deposit?

    @cash_book = Ledger::CashBook.new(@book, account, @period)
    respond_with_book(@cash_book.title, "cash-book-#{account.code}")
  end
end
