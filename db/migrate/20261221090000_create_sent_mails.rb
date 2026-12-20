# 会員への連絡メールを 1 か所にまとめる(docs/adr/0040)。
# 送った記録 sent_mails(イベント)と、添付に使う書類 mail_assets を作る。
# 本人専用の URL の送付(personal_link_deliveries)は、用件「登録内容の確認」の送ったメールに移してから表を消す
# (本文は残していなかったので空。暗号化した列は、そのまま写せる)。
class CreateSentMails < ActiveRecord::Migration[8.1]
  def up
    create_table :sent_mails do |t|
      t.references :person, null: false, foreign_key: true
      t.string :purpose, null: false
      t.string :email, null: false
      t.string :subject, null: false
      t.text :body
      t.references :sender, foreign_key: {to_table: :users}
      t.references :personal_link, foreign_key: true
      t.references :resolution, foreign_key: true
      t.datetime :sent_at, null: false
    end
    create_table :mail_assets do |t|
      t.string :name, null: false
      t.references :registrant, foreign_key: {to_table: :users}
      t.timestamps
    end
    execute <<~SQL
      INSERT INTO sent_mails (person_id, purpose, email, subject, sender_id, personal_link_id, sent_at)
      SELECT l.person_id, 'self_report', d.email, d.subject, d.sender_id, d.personal_link_id, d.sent_at
      FROM personal_link_deliveries d JOIN personal_links l ON l.id = d.personal_link_id
      ORDER BY d.id
    SQL
    drop_table :personal_link_deliveries
  end

  def down
    create_table :personal_link_deliveries do |t|
      t.references :personal_link, null: false, foreign_key: true
      t.references :sender, foreign_key: {to_table: :users}
      t.string :email, null: false
      t.string :subject, null: false
      t.datetime :sent_at, null: false
    end
    execute <<~SQL
      INSERT INTO personal_link_deliveries (personal_link_id, sender_id, email, subject, sent_at)
      SELECT personal_link_id, sender_id, email, subject, sent_at FROM sent_mails
      WHERE personal_link_id IS NOT NULL ORDER BY id
    SQL
    drop_table :sent_mails
    drop_table :mail_assets
  end
end
