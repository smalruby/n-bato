require "application_system_test_case"

# 証憑を登録したあと編集しても、写真が残る(#139)
class VoucherEditSystemTest < ApplicationSystemTestCase
  test "写真つきで登録し、補足だけを直しても写真が残る。写真を足すこともできる" do
    sign_in_as_ai
    visit new_voucher_path
    attach_file "ファイル（写真・PDF。複数可）", file_fixture("receipt.png")
    fill_in "説明（何の支払い・入金か。どの事業か）", with: "見本のケーブル"
    click_on "保存"
    assert_text "証憑を登録しました"
    assert_selector "img[src*='/files/']", count: 1

    click_on "編集"
    fill_in "補足", with: "見本の補足"
    click_on "保存"
    assert_text "証憑を更新しました"
    assert_text "見本の補足"
    assert_selector "img[src*='/files/']", count: 1

    click_on "編集"
    attach_file "ファイルを足す（写真・PDF。複数可）", file_fixture("receipt.png")
    click_on "保存"
    assert_text "証憑を更新しました"
    assert_selector "img[src*='/files/']", count: 2
    assert evaluate_script("[...document.querySelectorAll(\"img[src*='/files/']\")].every(i => i.complete && i.naturalWidth > 0)")

    click_on "編集"
  end
end
