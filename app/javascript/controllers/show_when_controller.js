import { Controller } from "@hotwired/stimulus"

// 選んだ値のときだけ欄を出す(証憑の「だれが立て替えたか」は、支払い方が立替のときだけ)
export default class extends Controller {
  static targets = [ "source", "part" ]

  connect() { this.update() }

  update() {
    if (!this.hasSourceTarget) return
    this.partTargets.forEach((part) => { part.hidden = part.dataset.showWhenValue !== this.sourceTarget.value })
  }
}
