const root = document.getElementById('bank')
const S = { labels: {}, data: null, creator: null, tab: 'overview', busy: false, pin: '', design: 1, term: 1 }

const t = (key, ...args) => {
  let text = S.labels[key] ?? key
  for (const a of args) text = text.replace('%s', a)
  return text.replaceAll('%%', '%')
}
const known = key => S.labels[key] !== undefined
const num = n => Number(n || 0).toLocaleString()
const money = n => `$${num(n)}`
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
  for (const kid of kids.flat()) if (kid !== null && kid !== undefined && kid !== false && kid !== '') el.append(kid)
  return el
}

const ICONS = {
  bank: 'M3 9l9-6 9 6H3zM5 11v7M10 11v7M14 11v7M19 11v7M3 21h18', overview: 'M4 4h7v7H4zM13 4h7v4h-7zM13 11h7v9h-7zM4 14h7v6H4z',
  transfer: 'M4 8h14M14 4l4 4-4 4M20 16H6M10 12l-4 4 4 4', savings: 'M5 11a7 6 0 0 1 13-2h2v5h-2l-2 3v3h-3v-2h-3v2H7v-3l-2-3zM15 10h.01',
  card: 'M3 6h18v12H3zM3 10h18M7 15h4', loans: 'M12 3v18M16 7H10a2.500 2.500 0 0 0 0 5h4a2.500 2.500 0 0 1 0 5H7', company: 'M4 8h16v12H4zM9 8V5h6v3M4 13h16',
  business: 'M4 21V9l8-6 8 6v12M9 21v-7h6v7', history: 'M12 7v5l3 2M4 12a8 8 0 1 0 3-6L4 9M4 4v5h5', close: 'M6 6l12 12M18 6L6 18',
}
function icon(name, size = 17) {
  const ns = 'http://www.w3.org/2000/svg'
  const svg = document.createElementNS(ns, 'svg')
  for (const [k, v] of Object.entries({ viewBox: '0 0 24 24', width: size, height: size, fill: 'none', stroke: 'currentColor', 'stroke-width': 1.8, 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' })) svg.setAttribute(k, v)
  const path = document.createElementNS(ns, 'path')
  path.setAttribute('d', ICONS[name] || ICONS.bank)
  svg.append(path)
  return svg
}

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
  setTimeout(() => node.remove(), 2800)
}

// Sends an action. The answer is the whole new state, so the screen is redrawn from it.
async function act(name, data = {}) {
  if (S.busy) return false
  S.busy = true
  const res = await post('rpc', { name, data })
  S.busy = false
  if (!res.ok) {
    toast(t(res.err || 'err_generic'))
    return false
  }
  if (S.data && name.indexOf('creator') !== 0) {
    S.data = res
    render()
    if (res.msg) toast(res.msg, true)
  }
  return res
}

// A text box. While it has the cursor the game gets no keys.
function field(placeholder, opts = {}) {
  const node = h('input', { type: opts.type || 'text', placeholder, maxLength: opts.max || 9, value: opts.value ?? '', autocomplete: 'off', 'aria-label': placeholder, inputMode: opts.numeric ? 'numeric' : undefined })
  if (opts.numeric) node.addEventListener('input', () => { node.value = node.value.replace(opts.decimal ? /[^\d.]/g : /\D/g, '') })
  node.addEventListener('focus', () => post('typing', { on: true }))
  node.addEventListener('blur', () => post('typing', { on: false }))
  if (opts.enter) node.addEventListener('keydown', e => { if (e.key === 'Enter') opts.enter() })
  return node
}
const amountField = (enter, value) => field(t('amount'), { numeric: true, enter, value })
const button = (text, onclick, cls = '', disabled = false) => h('button', { class: cls, text, onclick, disabled })
const box = (title, ...kids) => h('div', { class: 'box' }, title && h('h3', {}, ...(Array.isArray(title) ? title : [h('span', { text: title })])), ...kids)
const kv = (k, v, warn) => h('div', { class: 'kv' }, h('span', { text: k }), h('span', { class: warn ? 'warnText' : '', text: v }))
const empty = key => h('div', { class: 'empty', text: t(key) })

function confirm(text, yes) {
  const win = root.querySelector('.win')
  const bg = h('div', { class: 'modalbg' }, h('div', { class: 'modal', role: 'dialog' }, h('div', { text }),
    h('div', { class: 'line split' }, button(t('cancel'), () => bg.remove()), button(t('confirm'), () => { bg.remove(); yes() }, 'primary'))))
  win.append(bg)
}

/* ---------------------------------------------------------------- shared pieces */
const isIn = row => row.kind === 'deposit' || row.kind === 'in'
function txTitle(row) {
  if (row.kind === 'deposit') return t('tx_deposit')
  if (row.kind === 'withdraw') return t('tx_withdraw')
  const key = 'tx_' + row.label
  return known(key) ? t(key) : t('tx_other')
}
const when = unix => new Date(unix * 1000).toLocaleString([], { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })
function txRow(row) {
  const detail = row.kind === 'deposit' || row.kind === 'withdraw' ? (row.label === 'atm' ? t('atm') : '') : row.detail
  return h('div', { class: 'row' },
    h('div', { class: 'grow' }, h('div', { text: txTitle(row) }), h('div', { class: 'sub', text: [when(row.created), detail].filter(Boolean).join(' · ') })),
    h('div', { class: 'amt ' + (isIn(row) ? 'in' : 'out'), text: (isIn(row) ? '+' : '−') + money(row.amount) }))
}
const txList = rows => rows.length ? h('div', { class: 'list' }, rows.map(txRow)) : empty('no_history')

function quickAmounts(input, all) {
  return h('div', { class: 'line split' }, [100, 500, 1000, 5000].map(v => button(money(v), () => { input.value = v }, 'small')),
    all !== undefined && button(t('all'), () => { input.value = Math.min(all, S.data.max) }, 'small'))
}

function cashBox(atm) {
  const d = S.data
  const input = amountField()
  return box(t('cash_desk'), input, quickAmounts(input),
    h('div', { class: 'line split' },
      button('+ ' + t('deposit'), () => act('deposit', { amount: input.value }), atm ? '' : 'primary'),
      button('− ' + t('withdraw'), () => act('withdraw', { amount: input.value }), atm ? 'primary' : '')),
    atm && d.limit ? h('div', { class: 'muted', text: t('atm_limits', money(d.limit), money(d.daily)) }) : null)
}

function cardVisual(design, tier) {
  const d = S.data
  const n = String(d.number || '')
  return h('div', { class: 'card d' + (design || 1) },
    h('div', { class: 'top' }, h('div', {}, h('b', { text: t('title') })), h('div', { class: 'tier', text: tier ? t('tier_' + tier) : t('account') })),
    h('div', { class: 'chip' }),
    h('div', { class: 'num', text: n.replace(/(\d{4})(\d{4})/, '$1 $2') }),
    h('div', { class: 'bottom' }, h('div', {}, h('small', { text: t('holder') }), h('div', { text: d.name })), h('div', {}, h('small', { text: t('account_number') }), h('div', { text: n }))))
}

function chart(data) {
  const ns = 'http://www.w3.org/2000/svg'
  const el = (tag, attrs, text) => {
    const n = document.createElementNS(ns, tag)
    for (const [k, v] of Object.entries(attrs)) n.setAttribute(k, v)
    if (text) n.textContent = text
    return n
  }
  const rows = arr(data), W = 420, H = 120, base = H - 16
  const top = Math.max(1, ...rows.flatMap(r => [r.inn, r.out]))
  const svg = el('svg', { viewBox: `0 0 ${W} ${H}`, class: 'chart', preserveAspectRatio: 'none', role: 'img', 'aria-label': t('chart') })
  const pattern = el('pattern', { id: 'hatch', width: 5, height: 5, patternUnits: 'userSpaceOnUse', patternTransform: 'rotate(45)' })
  pattern.append(el('rect', { width: 5, height: 5, fill: '#fb923c' }), el('rect', { width: 2, height: 5, fill: '#7c3a0c' }))
  const defs = el('defs', {})
  defs.append(pattern)
  svg.append(defs, el('line', { x1: 0, y1: base, x2: W, y2: base, stroke: '#334155' }))
  const step = W / rows.length
  rows.forEach((r, i) => {
    const x = i * step + step / 2
    for (const [value, dx, fill, name] of [[r.inn, -15, '#2dd4bf', t('money_in')], [r.out, 1, 'url(#hatch)', t('money_out')]]) {
      const height = value > 0 ? Math.max(2, value / top * (base - 8)) : 0
      const bar = el('rect', { x: x + dx, y: base - height, width: 14, height, rx: 3, fill })
      bar.append(el('title', {}, `${name}: ${money(value)}`))
      svg.append(bar)
    }
    const day = new Date(Date.now() - (rows.length - 1 - i) * 86400000).toLocaleDateString([], { weekday: 'short' })
    svg.append(el('text', { x, y: H - 3, 'text-anchor': 'middle' }, day))
  })
  return svg
}

/* ---------------------------------------------------------------- tabs */
const TABS = {
  overview() {
    const d = S.data
    const sum = k => arr(d.chart).reduce((n, r) => n + r[k], 0)
    return [h('div', { class: 'cols wide-left' },
      h('div', { class: 'stack' },
        cardVisual(d.card?.tier ? d.card.design : 1, d.card?.tier),
        box([h('span', { text: t('chart') }), h('span', { class: 'legend' }, h('span', {}, h('i'), `${t('money_in')} ${money(sum('inn'))}`), h('span', {}, h('i', { class: 'out' }), `${t('money_out')} ${money(sum('out'))}`))], chart(d.chart))),
      h('div', { class: 'stack' }, cashBox(), box([h('span', { text: t('history') }), button(t('see_all'), () => go('history'), 'small')], txList(arr(d.history).slice(0, 4)))))]
  },

  transfer() {
    const d = S.data
    const holder = h('div', { class: 'muted', text: t('transfer_hint') })
    let timer
    const number = field(t('account_number'), { numeric: true, max: 8 })
    number.addEventListener('input', () => {
      clearTimeout(timer)
      holder.className = 'muted'
      if (number.value.length !== 8) { holder.textContent = t('transfer_hint'); return }
      timer = setTimeout(async () => {
        const res = await post('rpc', { name: 'lookup', data: { number: number.value } })
        holder.className = res.ok && res.holder ? '' : 'warnText'
        holder.textContent = res.ok && res.holder ? '✓ ' + res.holder : '✕ ' + t('err_account')
      }, 300)
    })
    const amount = amountField()
    const note = field(t('note'), { max: d.features.noteLength })
    const send = () => act('transfer', { number: number.value, amount: amount.value, note: note.value })
    return [h('div', { class: 'cols' },
      box(t('send_money'), number, holder, amount, quickAmounts(amount), note, button(t('send'), send, 'primary')),
      box(t('your_account'), h('div', { class: 'big', text: d.number }), h('div', { class: 'muted', text: t('share_number') })))]
  },

  savings() {
    const d = S.data
    const input = amountField()
    return [h('div', { class: 'cols' },
      box(t('savings'), h('div', { class: 'big', text: money(d.savings) }), d.interest > 0 && h('div', { class: 'muted', text: t('interest_rate', d.interest) })),
      box(t('move_money'), input, quickAmounts(input),
        h('div', { class: 'line split' }, button(t('to_savings'), () => act('savingsIn', { amount: input.value }), 'primary'), button(t('from_savings'), () => act('savingsOut', { amount: input.value })))))]
  },

  card() {
    const d = S.data
    const out = []
    const oldPin = d.hasPin ? field(t('pin_old'), { type: 'password', numeric: true, max: 4 }) : null
    const newPin = field(t('pin_new'), { type: 'password', numeric: true, max: 4 })
    const pinBox = box(t('pin'), h('div', { class: 'muted', text: t('pin_hint') }), oldPin, newPin,
      h('div', { class: 'line split' }, button(t('pin_save'), () => act('pinSet', { old: oldPin?.value, new: newPin.value }), 'primary'),
        d.hasPin && button(t('pin_remove'), () => act('pinSet', { old: oldPin.value, new: '' }))))
    if (!d.card) return [h('div', { class: 'cols' }, pinBox)]
    const preview = h('div', {}, cardVisual(S.design, d.card.tier))
    const swatches = h('div', { class: 'swatches' })
    for (let i = 1; i <= (d.designs || 1); i++) {
      swatches.append(h('button', { class: `swatch d${i}` + (S.design === i ? ' on' : ''), title: t('design') + ' ' + i, 'aria-label': t('design') + ' ' + i, 'aria-pressed': String(S.design === i),
        text: S.design === i ? '✓' : '', onclick: () => { S.design = i; render() } }))
    }
    out.push(h('div', { class: 'cols' }, box(t('your_card'), preview,
      d.card.tier ? h('div', { class: d.card.held ? 'muted' : 'warnText', text: d.card.held ? '✓ ' + t('card_held') : '! ' + t('card_missing') }) : h('div', { class: 'muted', text: t('card_none') }),
      h('div', { class: 'muted', text: t('design') }), swatches), pinBox))
    out.push(box(t('card_order'), h('div', { class: 'tiers' }, arr(d.tiers).map(tier => h('div', { class: 'tier-box' + (d.card.tier === tier.id ? ' on' : '') },
      h('b', { text: t('tier_' + tier.id) }), kv(t('price'), money(tier.price)), kv(t('limit_once'), money(tier.limit)), kv(t('limit_day'), money(tier.daily)),
      kv(t('score_needed'), num(tier.score), d.score < tier.score),
      button(d.card.tier === tier.id ? t('card_replace') : t('card_get'), () => confirm(t('confirm_card', t('tier_' + tier.id), money(tier.price)), () => act('cardOrder', { tier: tier.id, design: S.design })), 'primary', d.score < tier.score))))))
    return out
  },

  loans() {
    const d = S.data, l = d.loan
    const score = box(t('credit_score'), h('div', { class: 'big', text: num(d.score) }), h('div', { class: 'meter' }, h('i', { style: `width:${d.score / 10}%` })),
      h('div', { class: 'muted', text: t('score_hint') }), kv(t('borrow_limit'), money(l.max)))
    const c = l.current
    let right
    if (c && c.status === 'pending') {
      right = box(t('your_loan'), h('div', { class: 'big', text: money(c.principal) }), h('div', { class: 'muted', text: t('loan_waiting') }), button(t('loan_withdraw'), () => act('loanCancel')))
    } else if (c) {
      right = box(t('your_loan'), h('div', { class: 'big', text: money(c.left) }), h('div', { class: 'muted', text: t('still_owed') }),
        h('div', { class: 'meter' }, h('i', { style: `width:${c.total ? c.paid / c.total * 100 : 0}%` })),
        kv(t('borrowed'), money(c.principal)), kv(t('paid_back'), `${money(c.paid)} / ${money(c.total)}`),
        c.status === 'defaulted' ? kv(t('status'), '! ' + t('defaulted'), true) : kv(t('next_payment'), `${money(c.instalment)} · ${duration(c.nextIn)}`),
        c.missed > 0 && kv(t('missed'), String(c.missed), true),
        h('div', { class: 'line split' }, c.status !== 'defaulted' && button(t('pay_instalment'), () => act('loanPay'), 'primary'),
          button(t('pay_all', money(c.settle)), () => confirm(t('confirm_settle', money(c.settle)), () => act('loanPay', { all: true })))))
    } else if (l.wait) {
      right = box(t('apply'), h('div', { class: 'muted', text: t('loan_new_account', l.wait) }))
    } else if (l.own) {
      right = box(t('apply'), h('div', { class: 'muted', text: t('err_own_bank') }))
    } else {
      const terms = arr(l.terms)
      const amount = amountField(null)
      const summary = h('div', { class: 'muted' })
      const update = () => {
        const term = terms[S.term - 1], value = Number(amount.value)
        if (!term || !value) { summary.textContent = t('loan_range', money(l.min), money(l.max)); return }
        const each = Math.ceil(Math.ceil(value * (100 + term.rate) / 100) / term.n)
        summary.textContent = t('loan_summary', term.n, money(each), money(each * term.n))
      }
      amount.addEventListener('input', update)
      const choices = h('div', { class: 'line split' }, terms.map((term, i) => h('button', { class: 'small' + (S.term === i + 1 ? ' on' : ''), text: t('term_label', term.n, term.rate), 'aria-pressed': String(S.term === i + 1),
        onclick: e => { S.term = i + 1; [...choices.children].forEach(b => b.classList.toggle('on', b === e.currentTarget)); update() } })))
      update()
      right = box(t('apply'), amount, choices, summary, h('div', { class: 'muted', text: t('every_hours', l.hours) }),
        button(t('apply'), () => act('loanApply', { amount: amount.value, term: S.term }), 'primary'))
    }
    const homes = arr(l.mortgages)
    return [h('div', { class: 'cols' }, score, right), homes.length ? box(t('mortgages'), homes.flatMap(m => [h('div', { class: 'line split' }, h('b', { text: m.name })),
      kv(t('still_owed'), `${money(m.debt)} / ${money(m.total)}`), kv(t('next_payment'), `${money(m.weekly)} · ${duration(m.nextIn)}`), m.missed > 0 && kv(t('missed'), String(m.missed), true)]),
      h('div', { class: 'muted', text: t('mortgage_hint') })) : null]
  },

  company() {
    const c = S.data.company
    const input = amountField()
    const staff = arr(c.staff)
    const select = h('select', { 'aria-label': t('employee') }, staff.map(p => h('option', { value: p.id, text: p.name })))
    return [h('div', { class: 'cols' },
      h('div', { class: 'stack' },
        box(c.label, h('div', { class: 'big', text: money(c.balance) }), input,
          h('div', { class: 'line split' }, button('+ ' + t('deposit'), () => act('companyIn', { amount: input.value }), 'primary'), button('− ' + t('withdraw'), () => act('companyOut', { amount: input.value })))),
        box(t('pay_staff'), staff.length ? [select, h('div', { class: 'muted', text: t('pay_hint') }), button(t('pay'), () => act('companyPay', { id: Number(select.value), amount: input.value }), 'primary')] : empty('no_staff_online'))),
      box(t('company_log'), arr(c.log).length ? h('div', { class: 'list' }, arr(c.log).map(r => h('div', { class: 'row' },
        h('div', { class: 'grow' }, h('div', { text: t('clog_' + r.kind) + (r.detail ? ' · ' + r.detail : '') }), h('div', { class: 'sub', text: `${r.name} · ${when(r.created)}` })),
        h('div', { class: 'amt ' + (r.kind === 'in' ? 'in' : 'out'), text: (r.kind === 'in' ? '+' : '−') + money(r.amount) })))) : empty('no_history')))]
  },

  business() {
    const d = S.data, b = d.business
    if (b.forSale) {
      return [box(t('bank_for_sale'), h('div', { class: 'big', text: money(b.price) }), h('div', { class: 'muted', text: t('bank_pitch') }), kv(t('sell_back'), money(b.sellBack)),
        button(t('buy_bank'), () => confirm(t('confirm_buy', d.label, money(b.price)), () => act('bankBuy')), 'primary'))]
    }
    if (!b.role) return [box(t('business'), kv(t('owner'), b.owner), kv(t('withdraw_fee'), b.fee + '%'))]
    const owner = b.role === 'owner', manager = owner || b.role === 'manager'
    const amount = amountField()
    const left = [box([h('span', { text: t('vault') }), h('span', { text: t('role_' + b.role) })], h('div', { class: 'big', text: money(b.vault) }),
      h('div', { class: 'meter' }, h('i', { style: `width:${Math.min(100, b.vault / b.capacity * 100)}%` })),
      kv(t('capacity'), money(b.capacity)), kv(t('lent_out'), money(b.lent)), manager && amount,
      manager && h('div', { class: 'line split' }, button('+ ' + t('deposit'), () => act('vaultIn', { amount: amount.value }), 'primary'), owner && button('− ' + t('withdraw'), () => act('vaultOut', { amount: amount.value }))))]
    const right = []
    const requests = arr(b.requests)
    right.push(box(t('loan_requests'), requests.length ? h('div', { class: 'list' }, requests.map(r => h('div', { class: 'row' },
      h('div', { class: 'grow' }, h('div', { text: `${r.name} · ${money(r.principal)}` }), h('div', { class: 'sub', text: `${t('credit_score')} ${r.score ?? '-'} · ${r.terms} × · ${money(r.total)}` })),
      button('✓ ' + t('approve'), () => act('loanDecide', { id: r.id, approve: true }), 'small primary'),
      button('✕ ' + t('reject'), () => act('loanDecide', { id: r.id, approve: false }), 'small solid')))) : empty('no_requests')))
    if (manager) {
      const fee = field(t('withdraw_fee'), { numeric: true, decimal: true, max: 4, value: String(b.fee) })
      const rate = field(t('extra_interest'), { numeric: true, max: 2, value: String(b.rate) })
      const auto = h('input', { type: 'checkbox', checked: b.auto })
      right.push(box(t('settings'), h('div', { class: 'muted', text: `${t('withdraw_fee')} (0 - ${b.maxFee}%)` }), fee,
        h('div', { class: 'muted', text: `${t('extra_interest')} (0 - ${b.maxRate}%)` }), rate,
        h('label', { class: 'check' }, auto, t('auto_approve')), button(t('save'), () => act('bankSettings', { fee: Number(fee.value), rate: rate.value, auto: auto.checked }), 'primary')))
    }
    if (owner) {
      left.push(box(t('upgrades'), h('div', { class: 'list' }, arr(b.upgrades).map(u => h('div', { class: 'row' },
        h('div', { class: 'grow' }, h('div', { text: t('up_' + u.id) }), h('div', { class: 'sub', text: t('level', u.level, u.max) })),
        u.price ? button(money(u.price), () => confirm(t('confirm_upgrade', t('up_' + u.id), money(u.price)), () => act('bankUpgrade', { kind: u.id })), 'small primary') : h('span', { class: 'muted', text: '✓ ' + t('maxed') }))))))
      const staff = arr(b.staff)
      const id = field(t('player_id'), { numeric: true, max: 5 })
      const role = h('select', { 'aria-label': t('role') }, ['teller', 'manager'].map(r => h('option', { value: r, text: t('role_' + r) })))
      right.push(box([h('span', { text: t('staff') }), h('span', { text: `${staff.length} / ${b.places}` })],
        staff.length ? h('div', { class: 'list' }, staff.map(p => h('div', { class: 'row' }, h('div', { class: 'grow' }, h('div', { text: p.name }), h('div', { class: 'sub', text: t('role_' + p.role) })),
          button(t('remove'), () => act('staffFire', { citizenid: p.citizenid }), 'small')))) : empty('no_staff'),
        h('div', { class: 'line' }, id, role, button(t('hire'), () => act('staffHire', { id: id.value, role: role.value }), 'primary')), h('div', { class: 'muted', text: t('hire_hint') })))
      right.push(button(t('sell_bank', money(b.sell + b.vault)), () => confirm(t('confirm_sell', money(b.sell + b.vault)), () => act('bankSell')), 'solid'))
    }
    return [h('div', { class: 'cols' }, h('div', { class: 'stack' }, left), h('div', { class: 'stack' }, right))]
  },

  history() {
    const rows = arr(S.data.history)
    const list = h('div', {}, txList(rows))
    const filter = k => e => {
      [...e.currentTarget.parentElement.children].forEach(b => b.classList.toggle('on', b === e.currentTarget))
      list.replaceChildren(txList(rows.filter(r => k === 'all' || (k === 'in') === isIn(r))))
    }
    return [box(t('history'), h('div', { class: 'line' }, h('button', { class: 'small on', text: t('all'), onclick: filter('all') }),
      h('button', { class: 'small', text: '+ ' + t('money_in'), onclick: filter('in') }), h('button', { class: 'small', text: '− ' + t('money_out'), onclick: filter('out') })), list)]
  },
}

function duration(seconds) {
  if (!seconds) return t('due_now')
  const hours = Math.floor(seconds / 3600), minutes = Math.ceil((seconds % 3600) / 60)
  return hours > 0 ? `${hours} h ${minutes} m` : `${minutes} m`
}

/* ---------------------------------------------------------------- frames */
function go(tab) { S.tab = tab; render() }
const closeButton = () => h('button', { class: 'x', title: t('close'), 'aria-label': t('close'), onclick: () => post('close') }, icon('close'))

function available() {
  const d = S.data, f = d.features || {}
  return ['overview', f.transfers && 'transfer', f.savings && 'savings', 'card', d.loan && 'loans', d.company && 'company', d.business && 'business', 'history'].filter(Boolean)
}

function pinScreen() {
  const d = S.data
  const dots = h('div', { class: 'dots' }, [0, 1, 2, 3].map(i => h('i', { class: i < S.pin.length ? 'full' : '' })))
  return h('div', { class: 'win narrow' }, h('div', { class: 'body center' },
    h('div', { class: 'line' }, icon('bank', 22), h('b', { text: d.label })), h('div', { class: 'muted', text: t('enter_pin') }), dots,
    h('div', { class: 'pinpad' }, [1, 2, 3, 4, 5, 6, 7, 8, 9].map(n => button(String(n), () => press(String(n)))),
      button('⌫', () => { S.pin = S.pin.slice(0, -1); render() }), button('0', () => press('0')), h('button', { title: t('close'), 'aria-label': t('close'), onclick: () => post('close') }, icon('close'))),
    d.mode === 'bank' ? button(t('pin_forgot', money(d.pinReset)), () => confirm(t('confirm_reset', money(d.pinReset)), () => act('pinReset')), 'small') : null))
}

async function press(digit) {
  if (S.busy || S.pin.length >= 4) return
  S.pin += digit
  render()
  if (S.pin.length === 4) {
    const pin = S.pin
    S.pin = ''
    if (!await act('unlock', { pin })) {
      const message = root.querySelector('.toast')?.textContent
      render()
      if (message) toast(message.replace(/^✕ /, ''))
    }
  }
}

function atmScreen() {
  const d = S.data
  return h('div', { class: 'win narrow' },
    h('header', {}, h('div', { class: 'brand' }, h('div', { class: 'logo' }, icon('bank'))), h('h1', { text: d.label }), closeButton()),
    h('div', { class: 'body' }, box(t('balance'), h('div', { class: 'big', text: money(d.bank) }), h('div', { class: 'muted', text: `${t('cash')}: ${money(d.cash)}` })),
      cashBox(true), box(t('history'), txList(arr(d.history).slice(0, 4)))))
}

function bankScreen() {
  const d = S.data
  const tabs = available()
  if (!tabs.includes(S.tab)) S.tab = 'overview'
  const requests = arr(d.business?.requests).length
  return h('div', { class: 'win' },
    h('nav', {}, h('div', { class: 'brand' }, h('div', { class: 'logo' }, icon('bank')), h('b', { text: d.label })),
      tabs.map(id => h('button', { class: S.tab === id ? 'on' : '', title: t('tab_' + id), 'aria-label': t('tab_' + id), onclick: () => go(id) }, icon(id), h('span', { text: t('tab_' + id) }),
        id === 'business' && requests > 0 && h('em', { class: 'badge', text: String(requests) })))),
    h('div', { class: 'main' },
      h('header', {}, h('h1', { text: t('tab_' + S.tab) }),
        h('div', { class: 'pill' }, h('small', { text: t('cash') }), h('b', { text: money(d.cash) })),
        h('div', { class: 'pill' }, h('small', { text: t('bank_account') }), h('b', { text: money(d.bank) })), closeButton()),
      h('div', { class: 'body' }, TABS[S.tab]())))
}

/* ---------------------------------------------------------------- admin creator */
function creatorScreen() {
  const c = S.creator
  const type = h('select', { 'aria-label': t('type') }, [h('option', { value: 'bank', text: t('blip_bank') }), h('option', { value: 'atm', text: t('atm') })])
  const label = field(t('loc_label'), { max: 40 })
  const prop = h('select', { 'aria-label': t('prop') }, h('option', { value: '', text: t('no_prop') }), arr(c.props).map(p => h('option', { value: p, text: p })))
  const blip = h('input', { type: 'checkbox', checked: true })
  const ownable = h('input', { type: 'checkbox' })
  const price = field(t('price'), { numeric: true, value: String(c.price) })
  const bankOnly = h('div', { class: 'stack' }, h('label', { class: 'check' }, ownable, t('ownable')), price)
  const atmOnly = h('div', { class: 'stack' }, prop)
  const swap = () => { bankOnly.hidden = type.value !== 'bank'; atmOnly.hidden = type.value !== 'atm' }
  type.addEventListener('change', swap)
  swap()
  const save = async (name, data) => {
    const res = await act(name, data)
    if (res) { c.list = res.list; render(); toast(t('saved'), true) }
  }
  return h('div', { class: 'win' }, h('div', { class: 'main' },
    h('header', {}, h('h1', { text: t('creator') }), closeButton()),
    h('div', { class: 'body' }, h('div', { class: 'cols' },
      box(t('new_location'), h('div', { class: 'muted', text: t('creator_hint') }), type, label, h('label', { class: 'check' }, blip, t('show_blip')), atmOnly, bankOnly,
        button(t('add_here'), () => save('creatorAdd', { type: type.value, label: label.value, blip: blip.checked, prop: prop.value, ownable: ownable.checked, price: price.value }), 'primary')),
      box(t('locations'), h('div', { class: 'list' }, arr(c.list).map(l => h('div', { class: 'row' },
        h('div', { class: 'grow' }, h('div', { text: l.label }), h('div', { class: 'sub', text: `${l.type === 'atm' ? t('atm') : t('blip_bank')} · ${Math.round(l.x)}, ${Math.round(l.y)}${l.fixed ? ' · config' : ''}` })),
        !l.fixed && button(t('remove'), () => confirm(t('confirm_delete', l.label), () => save('creatorDelete', { key: l.key })), 'small')))))))))
}

function render() {
  const scroll = root.querySelector('.body')?.scrollTop || 0
  const tab = root.dataset.tab
  let screen
  if (S.creator) screen = creatorScreen()
  else if (S.data.locked) screen = pinScreen()
  else if (S.data.mode === 'atm') screen = atmScreen()
  else screen = bankScreen()
  root.replaceChildren(screen)
  root.dataset.tab = S.tab
  if (tab === S.tab) { const body = root.querySelector('.body'); if (body) body.scrollTop = scroll }
}

window.addEventListener('message', ({ data: m }) => {
  if (m.action === 'show') {
    S.labels = m.labels || {}
    S.data = m.data || null
    S.creator = m.creator || null
    S.tab = 'overview'
    S.busy = false
    S.pin = ''
    S.design = m.data?.card?.design || 1
    S.term = 1
    render()
    root.hidden = false
  } else if (m.action === 'hide') {
    root.hidden = true
    document.activeElement?.blur?.()
    root.replaceChildren()
  }
})
document.addEventListener('keydown', e => {
  if (root.hidden) return
  if (e.key === 'Escape') {
    const modal = root.querySelector('.modalbg')
    if (modal) modal.remove()
    else post('close')
  } else if (S.data?.locked && /^\d$/.test(e.key)) press(e.key)
  else if (S.data?.locked && e.key === 'Backspace') { S.pin = S.pin.slice(0, -1); render() }
})
