import { Controller } from "@hotwired/stimulus"

// 選んだ行の件数と合計を出す(立替の返金)。1 件も選んでいなければボタンを押せなくする
export default class extends Controller {
  static targets = [ "box", "total", "count", "submit" ]

  connect() { this.update() }

  update() {
    const checked = this.boxTargets.filter((b) => b.checked)
    this.totalTarget.textContent = checked.reduce((sum, b) => sum + Number(b.dataset.amount), 0).toLocaleString("ja-JP")
    this.countTarget.textContent = checked.length
    this.submitTarget.disabled = checked.length === 0
  }
}
