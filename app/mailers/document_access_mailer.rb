# 本人が押した書類を見る、短い間だけの URL(docs/adr/0041)。本人が自分で頼んだときに、登録済みのアドレスにだけ送る。
class DocumentAccessMailer < ApplicationMailer
  def url(link)
    @url = sealed_documents_url(token: link.generate_token_for(:documents))
    @organization = Organization.current
    mail subject: "押印した書類を見るための URL", to: link.person.email
  end
end
