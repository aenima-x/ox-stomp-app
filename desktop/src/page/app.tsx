import '@fontsource-variable/inter/wght.css'
import '@fontsource-variable/jetbrains-mono/wght.css'
import '@fontsource-variable/nunito/wght.css'
import '@fontsource/caveat-brush/latin-400.css'
import '@fontsource/roboto-condensed/latin-700.css'
import './style.css'
import './materials.ts'
import { Component, render } from 'preact'
import { useEffect } from 'preact/hooks'
import { AssignPage } from './assign.tsx'
import { CabPage, CabinetScene } from './cab.tsx'
import { useSize } from './canvas.tsx'
import { Desk, deskHeight } from './desk.tsx'
import { EQPage } from './eq.tsx'
import { Lamp, Logo } from './parts.tsx'
import { PresetList, PresetToggle } from './presets.tsx'
import { CompPage, DelayPage, ReverbPage } from './rack.tsx'
import { PresetMenu, PromptSheet, SaveBar } from './saving.tsx'
import { call, look, pedal, show, start, tabs, updates, type Tab } from './store.ts'

/** What the interface needs, with and without the presets. In a smaller window everything is made smaller. */
const needed = { width: 1100, narrow: 864, height: 806 }
let zoom = 1
function fit() {
  const width = innerWidth * zoom, height = innerHeight * zoom, next = Math.min(1, width / (look.showsPresets ? needed.width : needed.narrow), height / needed.height)
  if (Math.abs(next - zoom) > 0.002) { zoom = next; window.ox.zoom(next) }
}

/** Small, so that the pages keep their room. */
function UpdateNotice() {
  const { available, current } = updates
  return available ? <div class="update" role="status">
    <button title={`Open the download page. You have ${current}`} onClick={() => window.ox.update('open')}>
      <svg width="13" height="13" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="7.5" fill="currentColor" /><path d="M8 4v7M5 8.3 8 11.3l3-3" fill="none" stroke="#161311" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" /></svg>
      Version {available} available
    </button>
    <button class="close" aria-label="Dismiss the update" title="Hide until there is another version" onClick={() => window.ox.update('dismiss')}>
      <svg width="8" height="8" viewBox="0 0 8 8" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" aria-hidden="true"><path d="M1 1l6 6M7 1 1 7" /></svg>
    </button>
  </div> : null
}

function Header() {
  const p = pedal!
  return <header class="header">
    <div class="title-row">
      {!look.showsPresets && <PresetToggle />}
      <div class="title">
        <h1>{p.isNew ? p.imported : p.currentPresetName || 'No Preset'}</h1>
        <p><Lamp on size={6} /> {p.isNew ? 'Not saved yet' : p.imported ? `“${p.imported}” imported, not saved yet` : `OX Stomp connected · firmware ${p.firmware}`}</p>
      </div>
      <UpdateNotice />
      <SaveBar />
    </div>
    {p.notice && <div class="notice" role="alert"><span>{p.notice}</span><button onClick={() => call('dismissNotice')}>Dismiss</button></div>}
    <div class="tabs" role="tablist">
      {(Object.keys(tabs) as Tab[]).map(t => <button key={t} role="tab" aria-selected={t === look.tab} onClick={() => show({ tab: t })}>{tabs[t]}</button>)}
    </div>
  </header>
}

const pages: Record<Tab, () => preact.JSX.Element> = { cab: () => <CabPage />, eq: () => <EQPage key={look.eqTarget} />, comp: () => <CompPage />, delay: () => <DelayPage />, reverb: () => <ReverbPage />, pedal: () => <AssignPage /> }

function Workspace() {
  const [ref, size] = useSize<HTMLDivElement>()
  return <div class="workspace" ref={ref}>
    {size.height > 0 && <>
      <main class="editor">{pages[look.tab]()}</main>
      <Desk height={deskHeight(size)} />
    </>}
  </div>
}

function Waiting({ title, detail, busy }: { title: string, detail: string, busy: boolean }) {
  return <div class="waiting">
    <Logo color="var(--cream)" width={220} />
    <div class="waiting-scene"><CabinetScene cab="2x12_ace_top" /></div>
    <h1>{title}</h1><p>{detail}</p>{busy && <i class="spinner" />}
    <UpdateNotice />
  </div>
}

function Content() {
  switch (pedal?.status) {
    case 'connected': return <div class="window">{look.showsPresets && <PresetList />}<div class="column"><Header /><Workspace /></div>{look.menu && <PresetMenu menu={look.menu} />}{look.prompt && <PromptSheet prompt={look.prompt} />}</div>
    case 'loading': return <Waiting title="Reading the pedal…" detail="This takes a few seconds." busy />
    case 'failed': return <Waiting title="Couldn't Connect" detail={`${pedal.problem} Retrying…`} busy={false} />
    default: return <Waiting title="Connect your OX Stomp" detail="Power it on and connect it to your computer with a USB-C data cable." busy />
  }
}

class App extends Component {
  override componentDidMount() { start(() => this.setState({})); addEventListener('resize', () => { fit(); this.setState({}) }); void document.fonts.ready.then(() => this.setState({})) }
  render() { return <Fitted /> }
}
function Fitted() { useEffect(fit, [look.showsPresets]); return <Content /> }

render(<App />, document.body)
