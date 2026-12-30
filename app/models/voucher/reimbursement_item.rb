# 返金に入れた立替の仕訳(交差エンティティ)。#140
class Voucher::ReimbursementItem < ApplicationRecord
  belongs_to :reimbursement, class_name: "Voucher::Reimbursement"
  belongs_to :journal_entry
end
