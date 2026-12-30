require "test_helper"

# 立替の登録 → 記帳 → 引き出し → 返金の画面(#140、docs/adr/0042)
class ReimbursementsTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Date.new(2025, 9, 20)
    import_sample
    ensure_organization
    FiscalPeriod.ensure!
    Account.create!(fiscal_year: 2025, code: 305, name: "未  払  金")
    Account.create!(fiscal_year: 2025, code: 106, name: "普通  預金") unless Account.named("普通預金", 2025)
    @payer = Person.create!(name: "見本太郎", name_kana: "みほんたろう")
    sign_in
  end

  def account(code) = Account.find_by!(fiscal_year: 2025, code:)

  def register(**attrs)
    post vouchers_path, params: {voucher: {kind: "receipt", description: "コピー用紙", payment_method: "reimbursement", payer_id: @payer.id, **attrs}}
    Voucher.last
  end

  def booked(amount: 500)
    register.book_manually!(by: users(:one), entry_date: Date.new(2025, 9, 9), amount:, debit_account_id: account(658).id, credit_account_id: account(305).id, summary: "用紙").journal_entry
  end

  test "登録の画面は立替が既定で、日付は空。「これは私です」を選ぶと、次から自分が選ばれている" do
    get new_voucher_path
    assert_select "select[name='voucher[payment_method]'] option[selected][value=reimbursement]"
    assert_select "input[name='voucher[issued_on]'][value]", 0
    assert_select "select[name='voucher[payer_id]'] option[selected]", 0
    post vouchers_path, params: {payer_is_me: "1", voucher: {kind: "receipt", description: "用紙", payment_method: "reimbursement", payer_id: @payer.id}}
    get new_voucher_path
    assert_select "select[name='voucher[payer_id]'] option[selected][value='#{@payer.id}']"
    assert_select "input[name=payer_is_me]", 0
  end

  test "だれが立て替えたかを選ばないと登録できず、入れた文は残る" do
    register(payer_id: "")
    assert_response :unprocessable_content
    assert_match "だれが立て替えたか", response.body
    assert_select "textarea", text: /コピー用紙/
  end

  test "確認の画面は普通の言葉で出し、1 回で記帳できる" do
    v = register(issued_on: "2025-09-09", amount: 500)
    p = JournalProposal.propose!(voucher: v, model: "test", entry_date: Date.new(2025, 9, 9), amount: 500, debit_account: account(658),
      debit_department: Department.find_by!(fiscal_year: 2025, code: 113), credit_account: account(100), summary: "消耗品を買った", sub_summary: "コピー用紙", rationale: "テスト", confidence: "high")
    v.advance_status!
    get voucher_path(v)
    assert_select ".nb-voucher-headline", "2025/9/9 コピー用紙 500 円"
    assert_select ".nb-voucher-facts dd", "立替: 見本太郎さん"
    assert_select "details:not([open]) select[name='journal_proposal[credit_account_id]'] option[selected]", "305 未払金"
    post journal_proposal_approval_path(p)
    assert_equal "未払金", JournalEntry.order(:id).last.credit_account.display_name
    get voucher_path(v)
    assert_select ".nb-tag", "未返金"
    get edit_voucher_path(v)
    assert_match "記帳したので変えられません", response.body
    assert_select "select[name='voucher[payment_method]']", 0
  end

  test "科目と部門の食い違い・科目が無い・重複を知らせる" do
    register(issued_on: "2025-09-09", amount: 500)
    v = register(issued_on: "2025-09-09", amount: 500)
    admin = Department.find_or_create_by!(fiscal_year: 2025, code: 900) { it.name = "管理部門" }
    program = Department.find_by!(fiscal_year: 2025, code: 113)
    admin_expense = Account.find_or_create_by!(fiscal_year: 2025, code: 730) { it.name = "通信運搬費" }
    [[account(658), admin, "事業費の科目に、管理部門"], [admin_expense, program, "管理費の科目に、事業の部門"]].each do |debit, department, message|
      JournalProposal.propose!(voucher: v, model: "test", entry_date: Date.new(2025, 9, 9), amount: 500, debit_account: debit, debit_department: department,
        credit_account: account(100), summary: "用紙", rationale: "テスト", confidence: "low")
      get voucher_path(v)
      assert_match message, response.body
    end
    assert_match "同じ日付・金額の証憑がほかにあります", response.body

    account(305).delete
    get voucher_path(v)
    assert_match "科目を選んでください", response.body
    assert_select "details[open] form[action*=approval]"
  end

  test "証憑から自分で記帳する。貸方は支払い方から決まり、足りない欄は理由を出す" do
    v = register(issued_on: "2025-09-09", amount: 500, department_code: 113)
    get new_voucher_manual_entry_path(v)
    assert_select "select[name='journal_entry[credit_account_id]'] option[selected]", "305 未払金"
    assert_select "select[name='journal_entry[debit_department_id]'] option[selected]"
    entry = {entry_date: "2025-09-09", amount: "500", debit_account_id: account(658).id, credit_account_id: account(305).id, summary: "用紙"}
    post voucher_manual_entry_path(v), params: {journal_entry: entry.merge(debit_account_id: "")}
    assert_response :unprocessable_content
    assert_equal 0, v.reload.journal_proposals.count
    post voucher_manual_entry_path(v), params: {journal_entry: entry}
    assert_redirected_to voucher_path(v)
    assert_equal "booked", v.reload.status
    post voucher_manual_entry_path(v), params: {journal_entry: entry}
    assert_match "もう記帳して", flash[:alert]
    get new_voucher_manual_entry_path(v)
    assert_redirected_to voucher_path(v)
  end

  test "一覧から返すと、返金済みになる。記帳していない立替は理由を出す。現金が足りないと引き出しを記帳できる" do
    entry = booked(amount: 900_000)
    waiting = register(description: "まだの用紙", amount: 300)
    get root_path
    assert_select "a[href=?]", reimbursements_path, text: /未返金の立替 1 件・900,000 円/
    get reimbursements_path
    assert_select "input[type=checkbox][checked][name='entry_ids[]'][value='#{entry.id}']"
    assert_match "まだ記帳していないので", response.body
    assert_select "a[href=?]", voucher_path(waiting), text: /まだの用紙/
    assert_match "足りません", response.body

    post cash_withdrawals_path, params: {withdrawn_on: "2025-09-20", amount: "900,000"}
    assert_match "引き出しを記帳しました", flash[:notice]
    get reimbursements_path
    assert_no_match "足りません", response.body
    post cash_withdrawals_path, params: {withdrawn_on: "", amount: "1"}
    assert_match "引き出した日", flash[:alert]

    params = {person_id: @payer.id, entry_ids: [entry.id], reimbursed_on: "2025-09-20", payment_method: "cash"}
    post reimbursements_path, params: params
    assert_match "見本太郎さんに返した記録", flash[:notice]
    post reimbursements_path, params: params
    assert_match "返金済みか", flash[:alert]
    get reimbursements_path
    assert_select "table.nb-sheet tbody tr", 1
    get voucher_path(entry.journal_proposal.voucher)
    assert_select ".nb-tag", "返金済み"
    get vouchers_path
    assert_response :success
    get journal_entries_path(year: 2025)
    assert_response :success
    get journal_entry_path(Voucher::Reimbursement.last.journal_entry)
    assert_match "立替の返金でできた仕訳", response.body
  end

  test "引き出しの金額は千円単位。先に返して現金がマイナスになっても、あとから記帳できる" do
    cash = Ledger::Book.new.balance_as_of(account(100), Date.current)
    entry = booked(amount: cash + 1_234)
    get reimbursements_path
    assert_select ".nb-flash--alert input[name=amount][value='2000']", 1
    assert_select "input[name=amount]", 1
    post reimbursements_path, params: {person_id: @payer.id, entry_ids: [entry.id], reimbursed_on: "2025-09-20", payment_method: "cash"}

    get reimbursements_path
    assert_select ".nb-flash--alert", text: /帳簿の現金が -1,234 円です/
    assert_select ".nb-flash--alert input[name=amount][value='2000']", 1
    post cash_withdrawals_path, params: {withdrawn_on: "2025-09-20", amount: "2000"}

    get reimbursements_path
    assert_select ".nb-flash--alert", 0
    assert_select "details input[name=amount]:not([value])", 1
  end

  test "支払い方を決めずに記帳した証憑も、あとから立替の人を入れると返金の一覧に出る" do
    v = Voucher.create!(kind: "receipt", description: "先に記帳した用紙")
    entry = v.book_manually!(by: users(:one), entry_date: Date.new(2025, 9, 9), amount: 700, debit_account_id: account(658).id, credit_account_id: account(305).id, summary: "用紙").journal_entry
    get reimbursements_path
    assert_select "input[name='entry_ids[]']", 0

    get edit_voucher_path(v)
    assert_select "select[name='voucher[payment_method]']"
    patch voucher_path(v), params: {voucher: {payment_method: "reimbursement", payer_id: @payer.id}}
    assert_redirected_to voucher_path(v)
    get reimbursements_path
    assert_select "input[name='entry_ids[]'][value='#{entry.id}']"
    post reimbursements_path, params: {person_id: @payer.id, entry_ids: [entry.id], reimbursed_on: "2025-09-20", payment_method: "cash"}
    assert_equal 1, Voucher::Reimbursement.count
  end

  test "貸方が現金の仕訳の証憑を立替にすると、一覧に出ない理由を出す" do
    v = Voucher.create!(kind: "receipt", description: "現金の用紙")
    v.book_manually!(by: users(:one), entry_date: Date.new(2025, 9, 9), amount: 700, debit_account_id: account(658).id, credit_account_id: account(100).id, summary: "用紙")
    v.update!(payment_method: "reimbursement", payer: @payer)
    get voucher_path(v)
    assert_match "貸方が未払金でないので", response.body
  end

  test "監査の役割では返せない" do
    entry = booked
    users(:one).update!(allowed_roles: "clerk,auditor", role: "auditor")
    get reimbursements_path
    assert_response :success
    post reimbursements_path, params: {person_id: @payer.id, entry_ids: [entry.id], reimbursed_on: "2025-09-20", payment_method: "cash"}
    assert_equal 0, Voucher::Reimbursement.count
  end
end
