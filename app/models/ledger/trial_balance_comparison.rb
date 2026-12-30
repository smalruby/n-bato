require "csv"

module Ledger
  # 会計王の試算表を貼ったものと、n-bato の試算表の残高を、科目ごとに比べる。何も保存しない。
  # 1 行 1 科目で、はじめの欄が科目のコードか名前、最後の数字が残高。区切りはタブかカンマ(表計算ソフトからのコピー・CSV)。
  class TrialBalanceComparison
    Row = Data.define(:account, :ours, :theirs) do
      def difference = ours - theirs
    end

    NUMBER = /\A[-△▲]?\d+\z/

    # 読めなかった行(科目が見つからない・数字が無い)。見出しや合計の行もここに入る
    attr_reader :unread

    def initialize(trial, text)
      @trial = trial
      @accounts = Account.in_year(trial.statement.year).to_a
      @theirs = {}
      @unread = []
      text.to_s.each_line(chomp: true) { read(it) if it.present? }
    end

    def read_count = @theirs.size

    # 貼ったものか n-bato のどちらかに残高のある科目。違うものを先に出す
    def rows
      ours = @trial.rows.to_h { [it.account, it.closing] }.reject { |_, v| v.zero? }
      (ours.keys | @theirs.keys).sort_by(&:code)
        .map { Row.new(account: it, ours: ours.fetch(it, 0), theirs: @theirs.fetch(it, 0)) }
        .partition { !it.difference.zero? }.flatten
    end

    def differences = rows.reject { it.difference.zero? }

    private

    def read(line)
      cells = split(line).map { it.to_s.unicode_normalize(:nfkc).gsub(/[[:space:]]/, "") }
      account = find_account(cells)
      amount = cells.drop(1).map { it.delete(",¥\\円") }.rfind { it.match?(NUMBER) }
      return @unread << line.strip if account.nil? || amount.nil? || @theirs.key?(account)

      @theirs[account] = amount.sub(/\A[△▲]/, "-").to_i
    end

    def split(line)
      line.include?("\t") ? line.split("\t") : CSV.parse_line(line)
    rescue CSV::MalformedCSVError
      [line]
    end

    # コードで探し、無ければ名前で探す。同じ名前の科目が 2 つ以上あれば、どれか決められないので読まない
    def find_account(cells)
      return @accounts.find { it.code == cells.first.to_i } if cells.first.to_s.match?(/\A\d+\z/)

      found = @accounts.select { it.display_name.unicode_normalize(:nfkc) == cells.first }
      found.first if found.one?
    end
  end
end
