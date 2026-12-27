require "test_helper"

# 会計王の受け入れに通る形(#131)
class Kaikeiou::ImportLimitTest < ActiveSupport::TestCase
  setup { @row = Kaikeiou::SiwakeFile.parse(file_fixture("siwake_sample.txt").binread).rows.first }

  def fit(**attributes)
    Kaikeiou::ImportLimit.fit(Kaikeiou::SiwakeFile::Row.new(**@row.to_h, **attributes))
  end

  def bytes(text) = text.encode(Encoding::Windows_31J).bytesize

  test "収まっている行は変えない" do
    assert_equal @row, Kaikeiou::ImportLimit.fit(@row)
    exact = "あ" * 15
    assert_equal exact, fit(summary: exact).summary
    assert_not Kaikeiou::ImportLimit.shortens?(exact, "")
  end

  test "長い摘要は、補助摘要が空なら続きをそこに送り、入らない分は切る" do
    row = fit(summary: "あ" * 40, sub_summary: "")
    assert_equal ["あ" * 15, "あ" * 15], [row.summary, row.sub_summary]
    row = fit(summary: "あ" * 40, sub_summary: "い" * 16)
    assert_equal ["あ" * 15, "い" * 15], [row.summary, row.sub_summary]
    assert Kaikeiou::ImportLimit.shortens?("短い", "い" * 16)
  end

  test "全角の字の途中で切らない" do
    row = fit(summary: "a#{"あ" * 15}", sub_summary: "")
    assert_equal ["a#{"あ" * 14}", "あ"], [row.summary, row.sub_summary]
    assert_equal 29, bytes(row.summary)
  end

  test "会計王の文字コードに無い字は、近い字か ? にする" do
    row = fit(summary: "4月〜5月 😀", memo: "−1")
    assert_equal "4月～5月 ?", row.summary
    assert_equal "－1", row.memo
    assert_nothing_raised { Kaikeiou::SiwakeFile.new(rows: [row]).to_bytes }
  end
end
