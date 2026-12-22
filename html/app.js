const root = document.getElementById('bank')
const S = { labels: {}, cash: 0, bank: 0, history: [], mode: 'deposit', min: 1, max: 1000000, busy: false }
let cashEl, bankEl, input, listEl, confirmBtn, tabBtns = {}

const t = (key, ...args) => {
  let text = S.labels[key] ?? key
  for (const a of args) text = text.replace('%s', a)
  return text
}

function h(tag, props, ...kids) {
  const el = document.createElement(tag)
  for (const [k, v] of Object.entries(props || {})) {
    if (v === undefined || v === null || v === false) continue
    if (k === 'class') el.className = v
    else if (k === 'text') el.textContent = v
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v)
    else el[k] = v
  }
  for (const kid of kids.flat()) if (kid !== null && kid !== undefined && kid !== false) el.append(kid)
  return el
}

async function post(name, data = {}) {
  try {
    const res = await fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', body: JSON.stringify(data) })
    return (await res.json()) || {}
  } catch {
    return { ok: false, err: 'err_generic' }
  }
}

const money = n => `$${Number(n || 0).toLocaleString()}`

function toast(text, ok) {
  const screen = root.querySelector('.screen')
  if (!screen) return
  screen.querySelectorAll('.toast').forEach(el => el.remove())
  const el = h('div', { class: ok ? 'toast ok' : 'toast', text })
  screen.append(el)
  setTimeout(() => el.remove(), 2400)
}

// Bank building, drawn as SVG.
function bankIcon() {
  const ns = 'http://www.w3.org/2000/svg'
  const svg = document.createElementNS(ns, 'svg')
  for (const [k, v] of Object.entries({ viewBox: '0 0 24 24', width: '22', height: '22', fill: 'none', stroke: 'currentColor', 'stroke-width': '2', 'stroke-linejoin': 'round', 'aria-hidden': 'true' })) svg.setAttribute(k, v)
  const path = document.createElementNS(ns, 'path')
  path.setAttribute('d', 'M3 9l9-6 9 6H3zM5 11v7M10 11v7M14 11v7M19 11v7M3 21h18')
  svg.append(path)
  return svg
}

function renderBalances() {
  cashEl.textContent = money(S.cash)
  bankEl.textContent = money(S.bank)
}

function renderHistory() {
  listEl.replaceChildren()
  if (!S.history.length) return listEl.append(h('div', { class: 'empty', text: t('no_history') }))
  for (const row of S.history) {
    const incoming = row.kind === 'deposit'
    listEl.append(h('div', { class: 'row' },
      h('div', {}, h('div', { text: t(incoming ? 'hist_deposit' : 'hist_withdraw') }), h('div', { class: 'when', text: new Date(row.created * 1000).toLocaleString() })),
      h('div', { class: `amt ${incoming ? 'in' : 'out'}`, text: `${incoming ? '+' : '-'}${money(row.amount)}` })))
  }
}

function setMode(mode) {
  S.mode = mode
  for (const [k, btn] of Object.entries(tabBtns)) btn.className = k === mode ? 'btn on' : 'btn'
  confirmBtn.textContent = t(mode === 'deposit' ? 'confirm_deposit' : 'confirm_withdraw')
}

function amountValue() {
  const n = Number(input.value)
  return Number.isInteger(n) && n > 0 ? n : null
}

async function submit() {
  if (S.busy) return
  const amount = amountValue()
  if (!amount) return toast(t('err_amount'))
  S.busy = true
  confirmBtn.disabled = true
  const res = await post(S.mode, { amount })
  S.busy = false
  confirmBtn.disabled = false
  if (!res.ok) return toast(t(res.err || 'err_generic'))
  S.cash = res.cash
  S.bank = res.bank
  S.history = res.history || []
  input.value = ''
  renderBalances()
  renderHistory()
  toast(t(S.mode === 'deposit' ? 'deposited' : 'withdrawn', amount.toLocaleString()), true)
}

function quick(value) {
  const available = S.mode === 'deposit' ? S.cash : S.bank
  input.value = value === 'all' ? String(Math.min(available, S.max)) : String(value)
  input.focus()
}

function render() {
  cashEl = h('div', { class: 'val' })
  bankEl = h('div', { class: 'val' })
  listEl = h('div', { class: 'list' })
  input = h('input', { type: 'text', inputMode: 'numeric', maxLength: 9, placeholder: t('amount'), autocomplete: 'off' })
  input.addEventListener('input', () => { input.value = input.value.replace(/\D/g, '') })
  input.addEventListener('keydown', e => { if (e.key === 'Enter') submit() })
  confirmBtn = h('button', { class: 'btn primary', onclick: submit })
  tabBtns = {
    deposit: h('button', { class: 'btn', text: t('deposit'), onclick: () => setMode('deposit') }),
    withdraw: h('button', { class: 'btn', text: t('withdraw'), onclick: () => setMode('withdraw') }),
  }
  root.replaceChildren(h('div', { class: 'screen' },
    h('div', { class: 'head' }, h('div', { class: 'logo' }, bankIcon()), h('h2', { text: t('title') }),
      h('button', { class: 'btn small', text: '✕', title: t('close'), ariaLabel: t('close'), onclick: () => post('close') })),
    h('div', { class: 'body' },
      h('div', { class: 'balances' },
        h('div', { class: 'card' }, h('div', { class: 'sub', text: t('cash') }), cashEl),
        h('div', { class: 'card bank' }, h('div', { class: 'sub', text: t('bank_account') }), bankEl)),
      h('div', { class: 'tabs' }, tabBtns.deposit, tabBtns.withdraw),
      input,
      h('div', { class: 'quick' },
        [100, 500, 1000].map(v => h('button', { class: 'btn', text: money(v), onclick: () => quick(v) })),
        h('button', { class: 'btn', text: t('all'), onclick: () => quick('all') })),
      confirmBtn,
      h('h3', { text: t('history') }),
      listEl)))
  renderBalances()
  renderHistory()
  setMode(S.mode)
  input.focus()
}

window.addEventListener('message', e => {
  const d = e.data || {}
  if (d.action === 'show') {
    S.labels = d.labels || {}
    S.cash = d.cash || 0
    S.bank = d.bank || 0
    S.history = d.history || []
    S.min = d.min || 1
    S.max = d.max || 1000000
    S.mode = 'deposit'
    render()
    root.hidden = false
  } else if (d.action === 'hide') {
    root.hidden = true
  }
})

document.addEventListener('keydown', e => { if (e.key === 'Escape') post('close') })
