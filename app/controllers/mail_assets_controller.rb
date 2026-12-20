# 添付する書類の一覧・登録・削除。docs/adr/0040
class MailAssetsController < ApplicationController
  def index
    @assets = MailAsset.ordered.with_attached_file.includes(:registrant)
  end

  def create
    MailAsset.register!(name: params[:name], upload: params[:file], by: Current.user)
    redirect_to mail_assets_path, notice: "登録しました。開いて中身を確かめてください"
  rescue ArgumentError => e
    redirect_to mail_assets_path, alert: e.message
  end

  def destroy
    MailAsset.find(params[:id]).discard!
    redirect_to mail_assets_path, notice: "消しました"
  end

  private

  def audit_scope = "sent_mails"
end
