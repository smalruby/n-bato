# 添付する書類の中身を出す(ログインした人だけ。#27)
class MailAssets::FilesController < ApplicationController
  def show
    asset = MailAsset.find(params[:mail_asset_id])
    response.headers["Cache-Control"] = "private, no-store"
    send_data asset.file.download, filename: asset.filename, type: "application/pdf", disposition: "inline"
  end
end
