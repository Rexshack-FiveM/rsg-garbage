// The depot panel, the admin panel and the small panel during a round. The two mouse games are in games.js.
const root = document.getElementById('app')
const roundEl = document.getElementById('round')
const S = { labels: {}, view: null, data: null, tab: 'routes', busy: false, board: { period: 'day', by: 'xp', res: null } }

const t = (key, ...args) => {
  let text = S.labels[key] ?? key
  for (const a of args) text = text.replace('%s', () => a)
  return text.replaceAll('%%', '%')
}
const num = n => Number(n || 0).toLocaleString()
const money = n => '$' + num(n)
// Empty Lua tables can arrive as objects, so lists are read through this.
const arr = v => Array.isArray(v) ? v : Object.values(v || {})

function h(tag, props, ...kids) {
  const el = document.createElement(tag)
  for (const [k, v] of Object.entries(props || {})) {
    if (v === undefined || v === null) continue
    if (k === 'class') el.className = v
    else if (k === 'text') el.textContent = v
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v)
    else if (k.includes('-')) el.setAttribute(k, v)
    else el[k] = v
  }
  for (const kid of kids.flat(2)) if (kid !== null && kid !== undefined && kid !== false) el.append(kid)
  return el
}

function icon(d, size = 18) {
  const ns = 'http://www.w3.org/2000/svg'
  const svg = document.createElementNS(ns, 'svg')
  for (const [k, v] of Object.entries({ viewBox: '0 0 24 24', width: size, height: size, fill: 'none', stroke: 'currentColor', 'stroke-width': 1.8, 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' })) svg.setAttribute(k, v)
  const path = document.createElementNS(ns, 'path')
  path.setAttribute('d', d)
  svg.append(path)
  return svg
}
const ICONS = { close: 'M6 6l12 12M18 6L6 18', lock: 'M6 11h12v9H6zM8 11V8a4 4 0 0 1 8 0v3', check: 'M5 13l4 4L19 7' }

async function post(name, body = {}) {
  try {
    const res = await fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', body: JSON.stringify(body) })
    return (await res.json()) || {}
  } catch {
    return { ok: false, err: 'err_generic' }
  }
}

function toast(text, ok) {
  const win = root.querySelector('.win')
  if (!win) return
  win.querySelectorAll('.toast').forEach(e => e.remove())
  const node = h('div', { class: ok ? 'toast ok' : 'toast', text: (ok ? '✓ ' : '✕ ') + text, role: 'status' })
  win.append(node)
  setTimeout(() => node.remove(), 3200)
}

// Sends an action. The answer is the whole new state, so the panel is redrawn from it.
async function act(name, data = {}) {
  if (S.busy) return
  S.busy = true
  const res = await post('rpc', { name, data })
  S.busy = false
  if (!res.ok) return toast(t(res.err || 'err_generic'))
  if (!S.data || res.started) return
  // An invitation taken or a crew left away from the depot has no new state.
  if (res.routes) S.data = res
  render()
  if (res.msg) toast(res.msg, true)
}

const close = () => post('close')
const button = (text, onclick, cls = '', disabled = false) => h('button', { class: cls, text, onclick, disabled })
const hint = text => h('div', { class: 'muted', text })
const box = (title, ...kids) => h('section', { class: 'box' }, title && h('h3', { text: title }), ...kids)

function meter(value, max, label) {
  const p = max > 0 ? Math.max(0, Math.min(100, value / max * 100)) : 0
  const bar = h('i')
  bar.style.width = p + '%'
  return h('div', { class: 'meter', role: 'progressbar', 'aria-label': label, 'aria-valuenow': Math.round(p) }, bar)
}

// A number box. While it has the cursor the game gets no keys.
function field(label, value, enter) {
  const node = h('input', { type: 'text', placeholder: label, maxLength: 6, value: value ?? '', autocomplete: 'off', inputMode: 'numeric', 'aria-label': label })
  node.addEventListener('input', () => { node.value = node.value.replace(/\D/g, '') })
  node.addEventListener('focus', () => post('typing', { on: true }))
  node.addEventListener('blur', () => post('typing', { on: false }))
  if (enter) node.addEventListener('keydown', e => { if (e.key === 'Enter') enter(node.value) })
  return node
}

function confirm(text, yes) {
  const bg = h('div', { class: 'modalbg' }, h('div', { class: 'modal', role: 'dialog' }, h('div', { text }),
    h('div', { class: 'line' }, button(t('cancel'), () => bg.remove()), button(t('confirm'), () => { bg.remove(); yes() }, 'primary'))))
  root.querySelector('.win').append(bg)
  bg.querySelector('.primary').focus()
}

const TABS = ['routes', 'crew', 'shop', 'achievements', 'board']
const views = {
  routes() {
    const d = S.data
    return [h('div', { class: 'cols' }, arr(d.routes).map(r => {
      const locked = d.level < r.level
      return h('section', { class: locked ? 'box route locked' : 'box route' },
        h('div', { class: 'head' }, h('b', { text: t('route_' + r.id) }), h('span', { class: 'tag' }, locked && icon(ICONS.lock, 13), t('level_n', r.level))),
        h('div', { class: 'facts' }, fact(t('containers'), num(r.stops)), fact(t(d.share && arr(d.members).length > 1 ? 'pay_shared' : 'pay_up_to'), money(r.pay)), fact('XP', '+' + num(r.xp))),
        button(t('start'), () => act('start', { route: r.id }), 'primary', locked || !d.working || !d.leader || d.round))
    })), !d.leader && hint(t('err_leader'))]
  },
  crew() {
    const d = S.data, members = arr(d.members)
    const id = field(t('player_id'), '', v => act('invite', { player: v }))
    return [h('div', { class: 'cols' },
      box(`${t('tab_crew')} (${members.length} / ${d.crewMax})`, members.map(m => h('div', { class: 'row' },
        h('div', { class: 'grow' }, h('div', { text: m.name + (m.me ? ` (${t('you')})` : '') }), h('div', { class: 'sub', text: m.leader ? t('leader') : t('member') })),
        d.leader && !m.me && !d.round && button(t('kick'), () => act('kick', { player: m.id }), 'small'))),
        members.length > 1 && button(t('crew_leave'), () => act('leave'), 'solid')),
      d.leader && d.crewMax > 1 && box(t('invite'), h('div', { class: 'line' }, id, button(t('invite'), () => act('invite', { player: id.value }), 'primary', d.round || members.length >= d.crewMax)),
        hint(t(d.share ? 'crew_hint_share' : 'crew_hint'))))]
  },
  shop() {
    const list = arr(S.data.shop), sum = list.reduce((n, i) => n + i.count * i.price, 0)
    return [h('div', { class: 'line top' }, hint(t('shop_hint')), button(t('sell_all', money(sum)), () => confirm(t('sell_ask'), () => act('sell')), 'primary', sum < 1)),
      h('div', { class: 'cols tight' }, list.map(i => h('div', { class: i.count ? 'row' : 'row dim' },
        h('div', { class: 'grow' }, h('div', { text: i.label }), h('div', { class: 'sub', text: t('each', money(i.price)) })),
        h('b', { text: '× ' + num(i.count) }), button(t('sell'), () => act('sell', { item: i.item }), 'small', i.count < 1))))]
  },
  achievements() {
    return [h('div', { class: 'cols tight' }, arr(S.data.achievements).map(a => {
      const ready = a.value >= a.goal
      return h('div', { class: a.claimed ? 'row dim' : 'row' }, h('div', { class: 'grow' },
        h('div', { text: t('ach_' + a.id) }), h('div', { class: 'sub', text: `${t('stat_' + a.stat)}: ${num(a.value)} / ${num(a.goal)}` }), meter(a.value, a.goal, t('ach_' + a.id)),
        h('div', { class: 'sub', text: `${money(a.money)}${a.xp ? ` · ${num(a.xp)} XP` : ''}` })),
        a.claimed ? h('span', { class: 'tag' }, icon(ICONS.check, 13), t('claimed_tag')) : button(t('claim'), () => act('claim', { id: a.id }), ready ? 'primary small' : 'small', !ready))
    }))]
  },
  board() {
    const b = S.board
    const pick = (key, list) => h('div', { class: 'seg' }, list.map(v => h('button', { class: b[key] === v ? 'on' : '', text: t('board_' + v), 'aria-pressed': String(b[key] === v), onclick: () => { b[key] = v; b.res = null; loadBoard() } })))
    const rows = b.res && arr(b.res.rows), prizes = b.res && arr(b.res.prizes)
    return [h('div', { class: 'line top' }, pick('period', ['day', 'season', 'all']), pick('by', ['xp', 'earned'])),
      !rows ? hint(t('loading')) : rows.length ? rows.map((r, i) => h('div', { class: r.me ? 'row me' : 'row' }, h('b', { class: 'place', text: i + 1 }),
        h('div', { class: 'grow', text: r.name + (r.me ? ` (${t('you')})` : '') }), h('b', { text: b.by === 'xp' ? num(r.value) + ' XP' : money(r.value) }))) : hint(t('board_empty')),
      prizes && prizes.length > 0 && hint(t('board_prizes', ...prizes.map(money)))]
  },
}
const fact = (label, value) => h('div', {}, h('span', { text: label }), h('b', { text: value }))

let boardAsk = 0
async function loadBoard() {
  const ask = ++boardAsk, b = S.board
  render()
  let res = await post('rpc', { name: 'board', data: { period: b.period, by: b.by } })
  if (!res.ok) { // asked again too soon
    await new Promise(r => setTimeout(r, 250))
    if (ask === boardAsk) res = await post('rpc', { name: 'board', data: { period: b.period, by: b.by } })
  }
  if (ask !== boardAsk || S.view !== 'panel') return
  b.res = res.ok ? res : { rows: [] }
  if (S.tab === 'board') render()
}

function panelPage() {
  const d = S.data
  return h('div', { class: 'win' },
    h('header', {}, h('h1', { text: t('title') }),
      h('div', { class: 'level' }, h('span', { text: `${t('level_n', d.level)} · ${num(d.xp)} / ${num(d.next)} XP` }), meter(d.xp, d.next, 'XP')),
      h('button', { class: 'x', onclick: close, title: t('close'), 'aria-label': t('close') }, icon(ICONS.close, 16))),
    !d.working && h('div', { class: 'notice' }, h('span', { text: t(d.hired ? 'err_switch' : d.hiring ? 'hire_text' : 'err_closed') }), !d.hired && d.hiring && button(t('hire'), () => act('hire'), 'primary')),
    d.invite && h('div', { class: 'notice' }, h('span', { text: t('invite_text', d.invite) }), button(t('join'), () => act('join'), 'primary', !d.working)),
    h('nav', {}, TABS.map(id => button(t('tab_' + id), () => { S.tab = id; id === 'board' ? loadBoard() : render() }, id === S.tab ? 'on' : ''))),
    h('div', { class: 'body' }, views[S.tab]()))
}

// ---------- admin
const set = (key, value) => act('adminSet', { key, value })
const toggle = (label, key, on) => h('button', { class: on ? 'switch on' : 'switch', role: 'switch', 'aria-checked': String(!!on), 'aria-label': label, onclick: () => set(key, on ? 0 : 1) }, h('i'), t(on ? 'on' : 'off'))
function number(label, key, value) {
  const node = field(label, value)
  const send = () => { if (node.value !== '' && Number(node.value) !== value) set(key, Number(node.value)) }
  node.addEventListener('change', send)
  node.className = 'num'
  return node
}
function adminPage() {
  const d = S.data
  return h('div', { class: 'win' },
    h('header', {}, h('h1', { text: t('admin_title') }), h('button', { class: 'x', onclick: close, title: t('close'), 'aria-label': t('close') }, icon(ICONS.close, 16))),
    h('div', { class: 'body' }, hint(t('admin_hint')),
      h('div', { class: 'cols tight' }, arr(d.general).map(s => h('div', { class: 'row' }, h('div', { class: 'grow' }, h('div', { text: t('set_' + s.key) }), !s.bool && h('div', { class: 'sub', text: `${s.min} - ${s.max}` })),
        s.bool ? toggle(t('set_' + s.key), s.key, s.value === 1) : number(t('set_' + s.key), s.key, s.value)))),
      h('table', {}, h('thead', {}, h('tr', {}, ['route', 'open', 'level', 'containers', 'pay_each'].map(k => h('th', { text: t(k) })))),
        h('tbody', {}, arr(d.routes).map(r => h('tr', {}, h('td', { text: t('route_' + r.id) }), h('td', {}, toggle(t('route_' + r.id), 'on:' + r.id, r.on === 1)),
          ['level', 'stops', 'pay'].map(k => h('td', {}, number(`${t('route_' + r.id)} ${k}`, `${k}:${r.id}`, r[k])))))))))
}

function render() {
  if (!S.data || (S.view !== 'panel' && S.view !== 'admin')) return
  const top = root.querySelector('.body')?.scrollTop || 0
  const old = root.querySelector('.toast')
  root.replaceChildren(S.view === 'panel' ? panelPage() : adminPage())
  root.querySelector('.win').classList.toggle('still', S.drawn === S.view)
  S.drawn = S.view
  root.querySelector('.body').scrollTop = top
  if (old) root.querySelector('.win').append(old)
}

// The panel during a round.
function drawRound(d) {
  roundEl.hidden = !d
  if (!d) return
  roundEl.className = ['right', 'left', 'top-left', 'top'].includes(d.position) ? d.position : 'right'
  const crew = arr(d.crew)
  roundEl.replaceChildren(h('h1', { text: d.text.title }), h('div', { class: 'status', text: d.text.status }),
    h('div', { class: 'mrow' }, h('span', { text: d.text.containers }), h('b', { text: `${d.done} / ${d.total}` })), meter(d.done, d.total, d.text.containers),
    crew.length > 1 ? h('div', { class: 'foot', text: `${d.text.crew}: ${crew.join(', ')}` }) : '')
}

window.addEventListener('message', ({ data }) => {
  if (data.action === 'show') {
    S.labels = data.labels || {}
    S.view = data.view
    S.data = data.data
    S.busy = false
    S.drawn = null
    if (data.view === 'panel') S.tab = 'routes'
    root.hidden = false
    if (data.view === 'sort') Games.sort(data.data)
    else if (data.view === 'clean') Games.clean(data.data)
    else render()
  } else if (data.action === 'data' && S.view === 'panel') {
    S.data = data.data
    if (!root.querySelector('.modalbg')) render()
  } else if (data.action === 'hide') {
    Games.stop()
    S.view = S.data = null
    root.hidden = true
    root.replaceChildren()
  } else if (data.action === 'round') drawRound(data.data)
})
window.addEventListener('keydown', e => {
  if (e.key !== 'Escape' || !S.view) return
  const modal = root.querySelector('.modalbg')
  if (modal) modal.remove()
  else if (S.view === 'sort') Games.finish() // what was sorted so far counts
  else close()
})
