import { Controller } from "@hotwired/stimulus"

// 大きい写真を、送る前にブラウザで縮める(#140)。
// Claude API の上限は 1 枚 10 MB(base64 にしたあと)・縦横 8000 px。スマホの写真は超えることがあり、送るのも遅い。
// JPEG などでない写真(HEIC)も、ブラウザが読めれば JPEG にする。縮められないときは元のまま送る(登録は止めない)。
const MAX_EDGE = 3000
const MAX_BYTES = 5 * 1024 * 1024
const KEEP = [ "image/jpeg", "image/png", "image/gif", "image/webp" ]

export default class extends Controller {
  static targets = [ "input", "status", "submit" ]

  async shrink() {
    const files = [ ...this.inputTarget.files ]
    if (!files.some((f) => f.type.startsWith("image/"))) return
    this.busy = true
    this.submitTarget.disabled = true
    this.say("写真を確かめています…")
    const results = await Promise.all(files.map((f) => this.fit(f)))
    if (results.some((f, i) => f !== files[i])) {
      const transfer = new DataTransfer()
      results.forEach((f) => transfer.items.add(f))
      this.inputTarget.files = transfer.files
    }
    this.busy = false
    this.submitTarget.disabled = false
    this.say(`${files.length} 件を選びました${results.some((f, i) => f !== files[i]) ? "(大きい写真は縮めました)" : ""}`)
  }

  // 縮めている間に Enter などで送られないようにする
  guard(event) { if (this.busy) event.preventDefault() }

  async fit(file) {
    if (!file.type.startsWith("image/")) return file
    try {
      const bitmap = await createImageBitmap(file, { imageOrientation: "from-image" })
      const scale = Math.min(1, MAX_EDGE / Math.max(bitmap.width, bitmap.height))
      if (scale === 1 && file.size <= MAX_BYTES && KEEP.includes(file.type)) return file
      const canvas = document.createElement("canvas")
      canvas.width = Math.round(bitmap.width * scale)
      canvas.height = Math.round(bitmap.height * scale)
      const context = canvas.getContext("2d")
      context.fillStyle = "#fff" // 透けた PNG を JPEG にしたとき、黒くならないように
      context.fillRect(0, 0, canvas.width, canvas.height)
      context.drawImage(bitmap, 0, 0, canvas.width, canvas.height)
      const blob = await new Promise((resolve) => canvas.toBlob(resolve, "image/jpeg", 0.9))
      return blob ? new File([ blob ], file.name.replace(/\.[^.]*$/, "") + ".jpg", { type: "image/jpeg" }) : file
    } catch {
      return file
    }
  }

  say(text) {
    this.statusTarget.hidden = false
    this.statusTarget.textContent = text
  }
}
