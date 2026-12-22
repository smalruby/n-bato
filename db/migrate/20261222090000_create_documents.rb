# 書類の台帳(#117)。書類(リソース)と、押印・提出・閲覧(イベント)、提出に入れた書類(交差)を作る。
# 押印した書類を押印者が見られるようにし、通知書などの保管にも同じ台帳を使う。新しい表だけで、既存のデータは動かさない。
class CreateDocuments < ActiveRecord::Migration[8.1]
  def change
    create_table :documents do |t|
      t.string :kind, null: false
      t.string :title, null: false
      t.string :issuer, null: false, default: ""
      t.date :issued_on
      t.string :number, null: false, default: ""
      t.integer :fiscal_year
      t.string :physical_location, null: false, default: ""
      t.boolean :confidential, null: false, default: false
      t.text :purpose, null: false, default: ""
      t.text :usage, null: false, default: ""
      t.string :procedure_kind
      t.references :original_document, foreign_key: {to_table: :documents}
      t.references :registrant, foreign_key: {to_table: :users}
      t.timestamps
    end
    add_index :documents, [:kind, :fiscal_year]
    add_index :documents, [:procedure_kind, :fiscal_year]

    create_table :document_sealings do |t|
      t.references :document, null: false, foreign_key: true
      t.references :person, null: false, foreign_key: true
      t.string :seal_kind, null: false
      t.date :sealed_on
      t.references :recorder, foreign_key: {to_table: :users}
      t.index [:document_id, :person_id], unique: true
    end

    create_table :document_deliveries do |t|
      t.references :filing_destination, foreign_key: true
      t.string :destination_name, null: false, default: ""
      t.string :delivery_method, null: false, default: ""
      t.string :receipt_number, null: false, default: ""
      t.references :registration_filing, foreign_key: true
      t.references :recorder, foreign_key: {to_table: :users}
      t.date :delivered_on, null: false
    end

    create_table :document_delivery_items do |t|
      t.references :delivery, null: false, foreign_key: {to_table: :document_deliveries}
      t.references :document, null: false, foreign_key: true
      t.index [:delivery_id, :document_id], unique: true
    end

    create_table :document_views do |t|
      t.references :document, null: false, foreign_key: true
      t.references :person, foreign_key: true
      t.references :viewer, foreign_key: {to_table: :users}
      t.references :personal_link, foreign_key: true
      t.datetime :viewed_at, null: false
    end
  end
end
