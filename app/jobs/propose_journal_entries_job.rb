class ProposeJournalEntriesJob < ApplicationJob
  queue_as :default
  # 登録と同じトランザクションの中で頼むので、証憑が保存されてから始める(先に始まると、証憑が見つからずに落ちる。#139)
  self.enqueue_after_transaction_commit = true

  def perform(voucher) = Bookkeeper::ProposalGenerator.new(voucher).call
end
