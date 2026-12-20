# Slack に送る前に、会員などの個人情報を伏せる(docs/adr/0020)。
# 文はやることの題・変更の理由など、人が自由に書いたものを含むので、出口(SlackNotice.post!)で必ず通す。
# 伏せるもの: 登録してある人の氏名(姓だけも)・かな、敬称の付いた名前、住所・メール・電話・郵便番号。
# 役員(きょう在任)と利用者の氏名は伏せない(誰が変えたかは出してよい。デザインシステム「Slack への知らせ」)。
# 限界: 登録の無い人の、敬称の無い名前は見分けられない。
class SlackNotice::Scrubber
  NAME = "【伏せた名前】".freeze
  PATTERNS = {
    "【伏せたメールアドレス】" => /[\w.+-]+@[\w-]+(?:\.[\w-]+)+/,
    "【伏せた郵便番号】" => /〒\s?[0-9０-９]{3}[-－ー−‐]?[0-9０-９]{4}|(?<![0-9０-９])[0-9０-９]{3}[-－ー−‐][0-9０-９]{4}(?![0-9０-９])/,
    "【伏せた電話番号】" => /(?<![0-9０-９])0[0-9０-９]{1,4}[-－ー−‐(（]?[0-9０-９]{1,4}[-－ー−‐)）]?[0-9０-９]{3,4}(?![0-9０-９])/,
    # 番地の形(1-2-3、1丁目、2番地)があるものだけ(「松江市に2025年度の…」は住所にしない)
    "【伏せた住所】" => /[一-龥々ァ-ヶ]{1,8}[市郡区町村][一-龥々ぁ-んァ-ヶー]{0,12}?[0-9０-９]+(?:丁目|番地|番|[-－‐−の](?=[0-9０-９]))[0-9０-９丁目番地号のー\-－‐−]*/
  }.freeze
  HONORIFIC = /[一-龥々ァ-ヶー]{1,10}[ 　]?(?=(?:さん|様|さま|氏|君|くん|ちゃん)(?![一-龥]))/
  # 敬称に見えて、名前ではない語(敬称の手前の部分)
  NOT_NAMES = %w[皆 同 仕 模 多 客 神 王 一 各 彼 諸].freeze

  def self.call(text) = new.call(text)

  def call(text)
    out = text.to_s.dup
    kept = []
    # 役員と利用者の氏名は、いったん退けてから戻す
    allowed_names.each do |name|
      out = out.gsub(flexible(name)) do |m|
        kept << m
        "\u0000#{kept.size - 1}\u0000"
      end
    end
    Masker.known_values.each { |kind, value| out = out.gsub(value, "【伏せた#{Masker::LABELS.fetch(kind)}】") if value.length >= 4 }
    PATTERNS.each { |mark, re| out = out.gsub(re, mark) }
    hidden_names.each { out = out.gsub(flexible(it), NAME) }
    out = out.gsub(HONORIFIC) do |found|
      (NOT_NAMES.any? { found.strip.end_with?(it) }) ? found : NAME
    end
    out.gsub(/\u0000(\d+)\u0000/) { kept[$1.to_i] }
  end

  private

  # 姓と名の間の空白は、あってもなくても同じ名前にする
  def flexible(name) = Regexp.new(name.split(/[\s　]+/).map { Regexp.escape(it) }.join("[\\s　]*"))

  def allowed_names
    officers = OfficerTerm.serving_on(Date.current).map { it.person.name }
    (officers + User.pluck(:name)).compact_blank.uniq.sort_by { -it.length }
  end

  def hidden_names
    records = Person.includes(:name_changes).to_a
    names = records.flat_map { |p| [p.name, p.name_kana, *p.name_changes.flat_map { [it.name, it.name_kana, it.former_name] }] }
    names += (MemberApplication.all.to_a + SelfReport.all.to_a).flat_map { [it.name, it.name_kana] }
    names = names.compact_blank.uniq - allowed_names
    # 姓だけで書かれることもある(漢字・カタカナの 2 文字以上の姓。かなの姓はふつうの語に当たるので、敬称があるときだけ)
    families = names.filter_map { it.split(/[\s　]+/).then { |parts| parts.first if parts.size > 1 && parts.first.match?(/\A[一-龥々ァ-ヶ]{2,}\z/) } }
    (names + families).uniq.reject { it.length < 2 }.sort_by { -it.length }
  end
end
