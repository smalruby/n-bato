module VouchersHelper
  # 仕訳を普通の言葉で(「9/9 コピー用紙 500 円」「消耗品費(管理部門)」)。確認の画面で使う
  def entry_headline(entry)
    what = entry.sub_summary.presence || entry.summary
    "#{entry.entry_date.strftime("%Y/%-m/%-d")} #{what} #{yen(entry.amount)} 円"
  end

  def entry_account_label(account, department)
    return "(科目を選んでください)" unless account

    department ? "#{account.display_name}・#{department.long_name}" : account.display_name
  end

  # 事業費の科目に管理部門が付いている、など、科目と部門が食い違うとき(記帳は止めない)
  def entry_department_warning(entry)
    account = entry.debit_account
    department = entry.debit_department
    return unless account&.expense? && department

    if account.category == "program_expense" && department.admin?
      "事業費の科目に、管理部門が付いています。「直す」で科目か部門を選び直してください"
    elsif account.category == "admin_expense" && !department.admin?
      "管理費の科目に、事業の部門が付いています。「直す」で科目か部門を選び直してください"
    end
  end

  def payer_options = Person.includes(:name_changes).ordered.map { [it.name, it.id] }
  def department_options = Department.in_year(Current.working_year).ordered.map { [it.long_name, it.code] }
end
