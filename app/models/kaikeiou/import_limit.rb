module Kaikeiou
  # 会計王の仕訳データの受け入れに通る形にする(#131)。書き出すときだけ使い、Nばとの記録は変えない。
  #   - 取引摘要・補助摘要は CP932 で 30 バイトまで(超える行が 1 つでもあると、全件が中止になる。会計王18 で確かめた)
  #   - CP932 に無い字は、近い字か「?」にする(あると、書き出し自体ができない)
  module ImportLimit
    SUMMARY_BYTES = 30
    # 見た目が同じで CP932 に無い字 → CP932 にある字
    SIMILAR = {"\u301C" => "\uFF5E", "\u2212" => "\uFF0D", "\u2014" => "\u2015", "\u2016" => "\u2225", "\u00A0" => " "}.freeze

    module_function

    # 摘要が長く、補助摘要が空なら、続きを補助摘要に送る。それでも入らない分は切る
    def fit(row)
      strings = SiwakeFile::COLUMNS.filter_map { |_, attr, type| [attr, encodable(row[attr].to_s)] if type == :str }.to_h
      head, rest = split(strings[:summary])
      sub = strings[:sub_summary].presence || rest
      SiwakeFile::Row.new(**row.to_h, **strings, summary: head, sub_summary: split(sub).first)
    end

    # 会計王では短くなる(入りきらずに切れるか、続きが補助摘要に移る)か
    def shortens?(summary, sub_summary) = [summary, sub_summary].any? { split(encodable(it.to_s)).last.present? }

    def encodable(text)
      text.gsub(/[#{SIMILAR.keys.join}]/o, SIMILAR).encode(SiwakeFile::ENCODING, undef: :replace, replace: "?").encode(Encoding::UTF_8)
    end

    # 30 バイトに入る頭と、残り。字の途中では切らない
    def split(text)
      used = 0
      size = text.each_char.take_while { (used += it.encode(SiwakeFile::ENCODING).bytesize) <= SUMMARY_BYTES }.size
      [text[0, size], text[size..]]
    end
  end
end
