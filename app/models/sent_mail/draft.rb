# メールの下書き(用件ごとの件名・本文・相手の候補)。記録はしない(送ったら SentMail)。
class SentMail::Draft
  attr_reader :purpose, :resolution, :application

  def initialize(purpose:, resolution: nil, application: nil, person_ids: [])
    @resolution = resolution
    @application = application
    # もとになる申込・決議の無い用件は、そのほかの連絡にする
    @purpose = purposes.key?(purpose) ? purpose : "free"
    @person_ids = Array(person_ids).map(&:to_i)
  end

  # 画面で選べる用件。入会と同意は、もとになる申込・決議の画面から開いたときだけ
  def purposes
    SentMail::PURPOSES.reject { |key, _| (key == "welcome" && !application) || (key == "consent" && !resolution) }
  end

  # 送ってよい相手か。入会のお知らせは、本文にその人の入会日が入るので、申込の本人だけ
  def allowed?(person) = purpose != "welcome" || person.id == application.person_id

  # 相手の候補: 今年度の会員と在任の役員に、決まっている相手を足す
  def people
    @people ||= begin
      year = FiscalYear.current.year
      all = Person.includes(:memberships, :officer_terms, :person_years, :address_changes, :name_changes, :self_reports, :sent_mails).to_a
      all.select { allowed?(it) }.select { |p| selected.include?(p.id) || p.memberships.any? { it.fiscal_year == year } || p.officer_terms.any? { it.serving_on?(Date.current) } }
        .sort_by { [it.name_kana.to_s, it.name] }
    end
  end

  # はじめから選んでおく人
  def selected
    @selected ||= case purpose
    when "welcome" then [application&.person_id].compact
    when "consent" then resolution ? resolution.pending_voters.map(&:id) : []
    else @person_ids
    end
  end

  def subject = template.first
  def body = template.last

  private

  def template
    org = Organization.current&.name
    case purpose
    when "welcome" then [application.welcome_subject, application.welcome_body]
    when "consent"
      ["書面決議の同意のお願い(#{resolution.title})", letter(<<~TEXT)]
        #{resolution.body_label}の書面決議について、ご同意をお願いします。
        議案は、添付の提案書をご覧ください。

        同意される場合は、このメールに「すべての議案に同意します」と返信してください。
      TEXT
    when "withdrawal"
      ["退会届のお願い(#{org})", letter(<<~TEXT)]
        退会のお申し出をいただきました。
        お手数ですが、このメールに次の文を書いて返信してください。返信を退会届とします。

        「#{org}を退会します。(氏名)」
      TEXT
    when "self_report"
      ["住所などの登録内容の確認のお願い(#{org})", letter(<<~TEXT)]
        住所・氏名・連絡先の登録内容を確かめています。
        次の、あなた専用のページから届けてください。変わりがなければ「変わりありません」を押すだけです。

        #{SentMail::URL_MARK}

        このページは、引っ越しなどで内容が変わったときにも使えます。ほかの人には渡さないでください。
      TEXT
    else
      ["", letter("\n")]
    end
  end

  def letter(text) = "#{SentMail::NAME_MARK} 様\n\n#{Organization.current&.name}です。\n#{text}\n#{Organization.current&.name}\n"
end
