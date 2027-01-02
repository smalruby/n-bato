# 仕訳帳(年度のまとめ・月ごと)。監査で見せ、印刷して保存する(#149)
class JournalBooksController < ApplicationController
  include AccountBookPage

  def show
    @journal = Ledger::JournalBook.new(@statement, @period)
    respond_with_book("仕訳帳", "journal")
  end
end
