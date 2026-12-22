// The two mouse games: sorting on the conveyor belt and wiping a dirty container. The server checks the answers and the time taken.
const BIN_OF = { food: 'waste', cup: 'waste', sponge: 'waste', toy: 'waste', newspaper: 'paper', carton: 'paper', letter: 'paper', book: 'paper', can: 'metal', tin: 'metal', pipe: 'metal', key: 'metal' }
const PIECES = {
  food: 'M12 8c-4-3-8 0-7 5 1 4 4 8 7 6 3 2 6-2 7-6 1-5-3-8-7-5zM12 8c0-2 1-4 3-5', cup: 'M6 7h12l-2 14H8zM5 7l1-3h12l1 3M12 4l2-3',
  sponge: 'M3 8h18v9H3zM7 11h.01M11 14h.01M15 11h.01M18 14h.01', toy: 'M12 3a3 3 0 1 0 0 6a3 3 0 0 0 0-6zM12 9v6M7 11h10M12 15l-4 6M12 15l4 6',
  newspaper: 'M4 5h13v14H4zM17 9h3v8a2 2 0 0 1-3 2M7 8h7M7 11h7M7 14h4', carton: 'M3 8l9-4 9 4v9l-9 4-9-4zM3 8l9 4 9-4M12 12v9', letter: 'M3 6h18v12H3zM3 7l9 7 9-7',
  book: 'M5 4h11a3 3 0 0 1 3 3v13H8a3 3 0 0 1-3-3zM5 17a3 3 0 0 1 3-3h11', can: 'M7 5h10v15H7zM7 8h10M9 5l1-2h4l1 2', tin: 'M4 10h16v8H4zM4 10c0-3 16-3 16 0M4 13h16',
  pipe: 'M4 4v8a4 4 0 0 0 4 4h12M9 4v6a1 1 0 0 0 1 1h10M3 4h7M20 10v7', key: 'M8 11a4 4 0 1 0 0 8a4 4 0 0 0 0-8zM11 12l9-9M16 7l3 3M13 10l2 2',
}
const BINS = [['waste', 'ArrowLeft', '←', 'M5 7h14l-1 14H6zM3 7h18M9 7V4h6v3'], ['paper', 'ArrowDown', '↓', 'M6 3h9l4 4v14H6zM15 3v4h4M9 12h7M9 16h7'], ['metal', 'ArrowRight', '→', 'M7 5h10v15H7zM7 8h10M9 5l1-2h4l1 2']]

const Games = {
  timer: null,
  keys: null,
  finish: () => {},
  stop() {
    cancelAnimationFrame(this.timer)
    if (this.keys) window.removeEventListener('keydown', this.keys)
    this.timer = this.keys = null
    this.finish = () => {}
  },

  // Pieces roll along the belt one after the other. One that reaches the end was missed.
  sort({ items, seconds }) {
    this.stop()
    items = arr(items)
    const each = seconds * 1000 / items.length, answers = items.map(() => 'missed')
    let at = 0, since = performance.now(), right = 0, over = false
    const belt = h('div', { class: 'belt' }), score = h('b'), name = h('div', { class: 'piece-name', role: 'status' }), result = h('div', { class: 'result', role: 'status' })
    const pieces = items.map(id => h('div', { class: 'piece' }, icon(PIECES[id] || '', 46)))
    belt.append(...pieces)
    const show = () => {
      score.textContent = `${at} / ${items.length} · ✓ ${right}`
      name.textContent = at < items.length ? t('item_' + items[at]) : ''
      pieces.forEach((p, i) => { p.hidden = i < at || i > at + 3; p.classList.toggle('first', i === at) })
    }
    const next = bin => {
      if (over) return
      const ok = bin === BIN_OF[items[at]]
      answers[at] = bin || 'missed'
      if (ok) right++
      result.className = ok ? 'result ok' : 'result'
      result.textContent = ok ? '✓ ' + t('right') : '✕ ' + t(bin ? 'wrong' : 'missed')
      at++
      since = performance.now()
      show()
      if (at >= items.length) this.finish()
    }
    this.finish = () => {
      if (over) return
      over = true
      this.stop()
      setTimeout(() => post('gameDone', { answers }), 500)
    }
    const step = now => {
      const part = (now - since) / each
      pieces.forEach((p, i) => { if (i >= at && i <= at + 3) p.style.left = `calc((100% - 84px) * ${(1 - part) * (i === at ? 1 : 0) + (i > at ? 1 + (i - at) * 0.35 - part * 0.35 : 0)})` })
      belt.style.setProperty('--roll', `${-Math.round(now / 12) % 40}px`)
      if (part >= 1) next(null)
      if (!over) this.timer = requestAnimationFrame(step)
    }
    this.keys = e => {
      const bin = !e.repeat && BINS.find(b => b[1] === e.key)
      if (bin) { e.preventDefault(); next(bin[0]) }
    }
    window.addEventListener('keydown', this.keys)
    root.replaceChildren(h('div', { class: 'win game' }, h('header', {}, h('h1', { text: t('sort_title') }), score),
      h('div', { class: 'body' }, hint(t('sort_hint')), name, belt, result,
        h('div', { class: 'bins' }, BINS.map(([id, , arrow, path]) => h('button', { class: 'bin ' + id, onclick: e => { e.currentTarget.blur(); next(id) } }, icon(path, 34), h('b', { text: t('bin_' + id) }), h('kbd', { text: arrow })))))))
    show()
    this.timer = requestAnimationFrame(step)
  },

  // Hold the left button and wipe. The grime is a layer that is rubbed away; a coarse grid tells how much is left.
  clean({ seconds }) {
    this.stop()
    const W = 640, H = 340, CELL = 20, R = 36
    const canvas = h('canvas', { width: W, height: H, class: 'dirt', 'aria-label': t('clean_title') })
    const g = canvas.getContext('2d'), grime = document.createElement('canvas')
    grime.width = W
    grime.height = H
    const d = grime.getContext('2d')
    d.fillStyle = 'rgba(74,58,32,.55)'
    d.fillRect(0, 0, W, H)
    for (let i = 0; i < 160; i++) {
      d.fillStyle = `rgba(${50 + Math.random() * 45},${38 + Math.random() * 32},${18 + Math.random() * 18},${0.35 + Math.random() * 0.5})`
      d.beginPath()
      d.ellipse(Math.random() * W, Math.random() * H, 10 + Math.random() * 46, 8 + Math.random() * 26, Math.random() * 3, 0, 7)
      d.fill()
    }
    d.globalCompositeOperation = 'destination-out'
    const cols = W / CELL, rows = H / CELL, dirty = new Set(Array.from({ length: cols * rows }, (_, i) => i))
    const bar = h('i'), left = h('b')
    const start = performance.now()
    let over = false, last = null
    const end = clean => {
      if (over) return
      over = true
      this.stop()
      setTimeout(() => post('gameDone', { clean }), clean ? 500 : 0)
    }
    this.finish = () => end(false)
    const wipe = e => {
      if (!(e.buttons & 1)) { last = null; return }
      const box = canvas.getBoundingClientRect(), x = (e.clientX - box.left) * W / box.width, y = (e.clientY - box.top) * H / box.height
      const from = last || [x, y], n = Math.max(1, Math.ceil(Math.hypot(x - from[0], y - from[1]) / 12))
      for (let i = 1; i <= n; i++) {
        const px = from[0] + (x - from[0]) * i / n, py = from[1] + (y - from[1]) * i / n
        d.beginPath()
        d.arc(px, py, R, 0, 7)
        d.fill()
        for (const c of dirty) if (Math.hypot((c % cols + 0.5) * CELL - px, (Math.floor(c / cols) + 0.5) * CELL - py) < R) dirty.delete(c)
      }
      last = [x, y]
    }
    canvas.addEventListener('pointerdown', wipe)
    canvas.addEventListener('pointermove', wipe)
    const step = now => {
      const time = seconds - (now - start) / 1000, done = 1 - dirty.size / (cols * rows)
      g.fillStyle = '#2f6b57'
      g.fillRect(0, 0, W, H)
      g.fillStyle = 'rgba(255,255,255,.07)'
      for (let x = 30; x < W; x += 74) g.fillRect(x, 24, 30, H - 48)
      g.fillStyle = 'rgba(0,0,0,.28)'
      g.fillRect(0, 0, W, 16)
      g.fillRect(0, H - 16, W, 16)
      g.drawImage(grime, 0, 0)
      bar.style.width = Math.min(100, done / 0.96 * 100) + '%'
      left.textContent = Math.max(0, Math.ceil(time)) + ' s'
      if (done >= 0.96) end(true)
      else if (time <= 0) end(false)
      if (!over) this.timer = requestAnimationFrame(step)
    }
    root.replaceChildren(h('div', { class: 'win game' }, h('header', {}, h('h1', { text: t('clean_title') }), left),
      h('div', { class: 'body' }, hint(t('clean_hint')), canvas, h('div', { class: 'meter big' }, bar))))
    this.timer = requestAnimationFrame(step)
  },
}
