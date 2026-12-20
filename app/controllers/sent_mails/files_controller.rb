# 送ったメールの添付を出す(ログインした人だけ。#27)
class SentMails::FilesController < ApplicationController
  def show
    file = SentMail.find(params[:sent_mail_id]).files.find(params[:id])
    response.headers["Cache-Control"] = "private, no-store"
    send_data file.download, filename: file.filename.to_s, type: "application/pdf", disposition: "inline"
  end
end
