# 本人が押した書類のファイルを出す(ログインなし。docs/adr/0041)。開くたびに閲覧の記録を残す。
class SelfReportForms::SealedDocuments::FilesController < SelfReportForms::BaseController
  before_action :set_viewer

  def show
    document = @documents.find(params[:sealed_document_id])
    file = document.files.find(params[:id])
    Document::View.record!(document, person: @person, personal_link: @link)
    send_data file.download, filename: file.filename.to_s, type: file.content_type, disposition: "inline"
  end
end
