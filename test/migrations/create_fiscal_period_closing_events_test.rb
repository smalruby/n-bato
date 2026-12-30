require "test_helper"
require Rails.root.join("db/migrate/20261230120000_create_fiscal_period_closing_events")

# マイグレーション 20261230120000(年度の締めをイベントへ。docs/adr/0043)。使い捨ての SQLite で down → up → down と流す。
class CreateFiscalPeriodClosingEventsMigrationTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  class Scratch < ActiveRecord::Base # standard:disable Rails/ApplicationRecord
    self.abstract_class = true
  end

  setup do
    @dir = Dir.mktmpdir
    Scratch.establish_connection(adapter: "sqlite3", database: File.join(@dir, "migration.sqlite3"))
    @conn = Scratch.connection
    ActiveRecord::Base.connection.select_values("SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' ORDER BY rowid").each { @conn.execute(it) }
    migrate(:down)
  end

  teardown do
    Scratch.remove_connection
    FileUtils.remove_entry(@dir)
  end

  def migrate(direction)
    verbose, ActiveRecord::Migration.verbose = ActiveRecord::Migration.verbose, false
    CreateFiscalPeriodClosingEvents.new.exec_migration(@conn, direction)
  ensure
    ActiveRecord::Migration.verbose = verbose
  end

  def rows(sql) = @conn.select_all(sql).to_a

  test "締めた日の入った年度ごとに、締めたイベントを作る。戻すと、解いていない締めだけが列に戻る" do
    now = "2026-11-20 01:00:00"
    [[2022, "'2026-11-20'", "NULL"], [2023, "'2026-11-20'", "'2026-11-20 05:00:00'"], [2024, "NULL", "NULL"]].each do |year, on, at|
      @conn.execute("INSERT INTO fiscal_periods (year, closed_on, closed_at, created_at, updated_at) VALUES (#{year}, #{on}, #{at}, '#{now}', '#{now}')")
    end
    migrate(:up)
    closings = rows("SELECT p.year, c.closed_on, c.closed_at FROM fiscal_period_closings c JOIN fiscal_periods p ON p.id = c.fiscal_period_id ORDER BY p.year")
    assert_equal [[2022, "2026-11-20", "2026-11-20 14:59:59"], [2023, "2026-11-20", "2026-11-20 05:00:00"]], closings.map(&:values)

    @conn.execute("INSERT INTO fiscal_period_reopenings (closing_id, reason, reopened_at) SELECT id, '架空の誤り', '#{now}' FROM fiscal_period_closings ORDER BY id LIMIT 1")
    migrate(:down)
    assert_equal [[2022, nil], [2023, "2026-11-20"], [2024, nil]], rows("SELECT year, closed_on FROM fiscal_periods ORDER BY year").map(&:values)
  end
end
