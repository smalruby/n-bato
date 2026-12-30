# 年度を締めた・締めを解いたを、イベントに分ける(#35、docs/adr/0043)。
# いまの fiscal_periods の closed_on・closed_at・closed_by_id から、締めたイベントを 1 つずつ作り、列を消す。
# これまでに解いた締めは、列には残っていない(操作履歴にはある)ので作らない。
class CreateFiscalPeriodClosingEvents < ActiveRecord::Migration[8.1]
  def up
    create_table :fiscal_period_closings do |t|
      t.references :fiscal_period, null: false, foreign_key: true
      t.references :closer, foreign_key: {to_table: :users}
      t.date :closed_on, null: false # 人が入れる、締めた日
      t.datetime :closed_at, null: false # 記録した日時
    end

    create_table :fiscal_period_reopenings do |t|
      t.references :closing, null: false, foreign_key: {to_table: :fiscal_period_closings}, index: {unique: true}
      t.references :reopener, foreign_key: {to_table: :users}
      t.text :reason, null: false
      t.datetime :reopened_at, null: false
    end

    # 日時の無いもの(導入のころの記録)は、締めた日の終わり(日本時間)にする。「締めたあとの変更」の絞り込みがそう扱っていたため
    execute <<~SQL
      INSERT INTO fiscal_period_closings (fiscal_period_id, closer_id, closed_on, closed_at)
      SELECT id, closed_by_id, closed_on, COALESCE(closed_at, closed_on || ' 14:59:59') FROM fiscal_periods
      WHERE closed_on IS NOT NULL ORDER BY year
    SQL

    remove_index :fiscal_periods, :closed_by_id
    remove_column :fiscal_periods, :closed_by_id
    remove_column :fiscal_periods, :closed_on
    remove_column :fiscal_periods, :closed_at
  end

  def down
    add_column :fiscal_periods, :closed_on, :date
    add_column :fiscal_periods, :closed_by_id, :integer
    add_column :fiscal_periods, :closed_at, :datetime
    add_index :fiscal_periods, :closed_by_id
    add_foreign_key :fiscal_periods, :users, column: :closed_by_id

    # いま効いている締め(解いていないもの)だけを列に戻す
    execute <<~SQL
      UPDATE fiscal_periods SET (closed_on, closed_by_id, closed_at) =
        (SELECT c.closed_on, c.closer_id, c.closed_at FROM fiscal_period_closings c
         WHERE c.fiscal_period_id = fiscal_periods.id AND c.id NOT IN (SELECT closing_id FROM fiscal_period_reopenings)
         ORDER BY c.id DESC LIMIT 1)
    SQL

    drop_table :fiscal_period_reopenings
    drop_table :fiscal_period_closings
  end
end
