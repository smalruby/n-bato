require "application_system_test_case"

# 証憑を登録したあと編集しても、写真が残る(#139)
class VoucherEditSystemTest < ApplicationSystemTestCase
  test "写真つきで登録し、補足だけを直しても写真が残る。写真を足すこともできる" do
    sign_in_as_ai
    visit new_voucher_path
    attach_file "レシートの写真(PDF でも。いくつでも)", file_fixture("receipt.png")
    fill_in "何に使ったか(ひとことで)", with: "見本のケーブル"
    select vice, from: "だれが立て替えたか"
    click_on "登録する"
    assert_text "証憑を登録しました"
    assert_selector "img[src*='/files/']", count: 1

    click_on "証憑を直す"
    fill_in "補足(AI の確認事項への答えなど)", with: "見本の補足"
    click_on "更新する"
    assert_text "証憑を更新しました"
    assert_text "見本の補足"
    assert_selector "img[src*='/files/']", count: 1

    click_on "証憑を直す"
    attach_file "写真・PDF を足す(いくつでも)", file_fixture("receipt.png")
    click_on "更新する"
    assert_text "証憑を更新しました"
    assert_selector "img[src*='/files/']", count: 2
    assert evaluate_script("[...document.querySelectorAll(\"img[src*='/files/']\")].every(i => i.complete && i.naturalWidth > 0)")

    click_on "証憑を直す"
  end
end
