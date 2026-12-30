# 立替の登録から返金まで(#140、docs/adr/0042)。
# 証憑に支払い方・立て替えた人・部門(人が決めたとき)を足し、返金(イベント)と、返金に入れた仕訳(交差)の表を作る。
# 利用者に「名簿のだれか」を足す(立て替えた人の既定にする)。足すだけで、いまのデータは動かさない(いまの証憑の支払い方は「決めない」)。
class AddReimbursementToVouchers < ActiveRecord::Migration[8.1]
  def change
    change_table :vouchers do |t|
      t.string :payment_method, null: false, default: ""
      t.references :payer, foreign_key: {to_table: :people}
      t.integer :department_code # 部門は年度ごとの行なので、コードで持つ
    end
    add_reference :users, :person, foreign_key: true

    create_table :voucher_reimbursements do |t|
      t.references :person, null: false, foreign_key: true
      t.references :journal_entry, null: false, foreign_key: true, index: {unique: true}
      t.string :payment_method, null: false
      t.references :recorder, foreign_key: {to_table: :users}
      t.date :reimbursed_on, null: false
    end

    create_table :voucher_reimbursement_items do |t|
      t.references :reimbursement, null: false, foreign_key: {to_table: :voucher_reimbursements}
      t.references :journal_entry, null: false, foreign_key: true
      t.index [:reimbursement_id, :journal_entry_id], unique: true
    end
  end
end
