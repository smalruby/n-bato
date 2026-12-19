# 本人の届け(#93、docs/adr/0039)。表を足すだけで、いまのデータは変えない。
# personal_links は本人専用の URL(リソース)、self_reports は届いた届け(長いイベント)。ほかはイベントなので created_at などは持たない。
class CreateSelfReports < ActiveRecord::Migration[8.1]
  def change
    create_table :personal_links do |t|
      t.references :person, null: false, foreign_key: true
      t.string :token_digest, null: false, index: {unique: true}
      t.text :token, null: false
      t.timestamps
    end

    create_table :personal_link_revocations do |t|
      t.references :personal_link, null: false, foreign_key: true, index: {unique: true}
      t.references :revoker, foreign_key: {to_table: :users}
      t.datetime :revoked_at, null: false
    end

    create_table :personal_link_deliveries do |t|
      t.references :personal_link, null: false, foreign_key: true
      t.references :sender, foreign_key: {to_table: :users}
      t.text :email, null: false
      t.string :subject, null: false
      t.datetime :sent_at, null: false
    end

    create_table :self_reports do |t|
      t.references :personal_link, null: false, foreign_key: true
      t.references :person, null: false, foreign_key: true
      t.string :status, null: false, default: "received"
      t.datetime :submitted_at, null: false
      t.text :postal_code
      t.text :address
      t.date :moved_on
      t.string :moved_precision, null: false, default: ""
      t.string :moved_certainty, null: false, default: ""
      t.text :name
      t.text :name_kana
      t.date :changed_on
      t.text :email
      t.text :phone
      t.text :comment
    end

    create_table :self_report_approvals do |t|
      t.references :self_report, null: false, foreign_key: true, index: {unique: true}
      t.references :approver, foreign_key: {to_table: :users}
      t.datetime :approved_at, null: false
    end

    create_table :self_report_rejections do |t|
      t.references :self_report, null: false, foreign_key: true, index: {unique: true}
      t.references :rejecter, foreign_key: {to_table: :users}
      t.text :reason, null: false
      t.datetime :rejected_at, null: false
    end
  end
end
