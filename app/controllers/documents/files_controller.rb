# 書類のファイルを足す・出す(ログインした人だけ。#27)。機密の書類は、監査の役割には出さず、開くたびに記録を残す(docs/adr/0041)
class Documents::FilesController < ApplicationController
  before_action :set_document

  def show
    if @document.confidential?
      return redirect_to(document_path(@document), alert: "機密の書類は、監査の役割では開けません") if Current.user.auditor?

      Document::View.record!(@document, viewer: Current.user)
    end
    file = @document.files.find(params[:id])
    response.headers["Cache-Control"] = "private, no-store"
    send_data file.download, filename: file.filename.to_s, type: file.content_type, disposition: "inline"
  end

  def create
    @document.add_files!(params[:files])
    redirect_to document_path(@document), notice: "ファイルを足しました"
  rescue ArgumentError => e
    redirect_to document_path(@document), alert: e.message
  end

  private

  def set_document = @document = Document.find(params[:document_id])
  def audit_scope = "documents"
end
