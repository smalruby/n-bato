# 書類の台帳(デザインシステム「書類」、docs/adr/0041)。年度に依存しない。
class DocumentsController < ApplicationController
  include AutosaveResponse

  undoable_screen
  before_action :set_document, only: %i[show update destroy]
  rescue_from ArgumentError, with: :back_with_message

  def index
    @kind = params[:kind].presence_in(Document.kinds.pluck("key"))
    @word = params[:q].to_s
    @documents = Document.of_kind(@kind).matching(@word).ordered.with_attached_files.includes(sealings: :person, deliveries: :filing_destination)
  end

  def show
    @views = @document.views.includes(:person, :viewer).limit(20)
  end

  def new
    @document = Document.new(kind: params[:kind].presence_in(Document.kinds.pluck("key")) || Document.kinds.first["key"])
  end

  def create
    @document = Document.new(document_params)
    return render(:new, status: :unprocessable_content) unless @document.valid?

    document = Document.register!(document_params, uploads: params[:files], by: Current.user)
    redirect_to document, notice: "登録しました"
  rescue ArgumentError => e
    flash.now[:alert] = e.message
    render :new, status: :unprocessable_content
  end

  def update
    @document.assign_attributes(document_params)
    Audit.label!("書類「#{@document.audit_title}」を直した")
    @document.save
    respond_to do |format|
      format.json { autosave_response(@document) }
      format.html { redirect_to @document }
    end
  end

  def destroy
    @document.discard!
    redirect_to documents_path, notice: "書類を消しました"
  end

  private

  def set_document = @document = Document.find(params[:id])
  def document_params = params.require(:document).permit(*Document::FIELDS)
  def back_with_message(error) = redirect_to(document_path(@document), alert: error.message)
end
