# 本人の届けの一覧(デザインシステム「本人の届け」)。認めると記録になる。
class SelfReportsController < ApplicationController
  def index
    @reports = SelfReport.ordered.includes(:approval, :rejection, person: %i[address_changes name_changes])
  end
end
