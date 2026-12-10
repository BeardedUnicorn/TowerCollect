import { useEffect, useState } from 'react';
import { Spans } from '../blocks/Spans';
import { Table } from '../blocks/Table';
import { count, duration, figure, gained, speedText } from '../blocks/format';
import { keptFacts, keptReport, plain, plainSpans } from '../blocks/plain';
import { runWords } from '../labels';
import { useRemote } from '../remote';
import { situation, trouble, type Situation, type Tone } from '../standing';
import { colour, enemyColour } from '../theme';
import { Chevron, ConfirmButton, EmptyState, HexBadge, Notice, Panel, PauseIcon, Pill, PlayIcon, Setting, Skeleton, Sparkline, Stat, Stepper, Switch } from '../ui';

/// How the run stands, in one word or two and one tone: said once, at the top of the screen.
function state(now: Situation): { tone: Tone; word: string } {
  const status = now.status!;
  if (status.recogniserFailing) return { tone: 'bad', word: now.phase === 'paused' ? 'Paused · reader failing' : 'Reader failing' };
  if (now.phase === 'paused') return { tone: 'warn', word: runWords.paused };
  if (now.phase === 'stopping') return { tone: 'warn', word: runWords.stopping };
  if (now.phase === 'starting') return { tone: 'idle', word: runWords.starting };
  if (status.quiet >= 2) return { tone: 'bad', word: 'Stalled · no new wave' };
  if (status.quiet === 1) return { tone: 'warn', word: 'Capturing · no new wave' };
  return { tone: 'good', word: runWords.capturing };
}

/// The run in hand: how it stands, its tier and its wave.
function Hero({ now, wave }: { now: Situation; wave: number | null | undefined }) {
  const status = now.status!;
  const { tone, word } = state(now);
  return (
    <section className={'card hero ' + tone}>
      <div className="pills">
        <Pill tone={tone} dot pulse={tone === 'good'}>{word}</Pill>
        {status.dissonant && <Pill tone="gems">Dissonant{status.dissonant !== 'on' ? ` · ${status.dissonant} disabled` : ''}</Pill>}
        {status.tournament && <Pill tone="info">Tournament</Pill>}
      </div>
      <div className="hero-main">
        <HexBadge label="Tier" value={status.tier ?? '–'} />
        <div className="hero-wave"><span className="label">Wave</span><b>{wave != null ? count(wave) : '–'}</b></div>
      </div>
    </section>
  );
}

export function Live({ go }: { go: (tab: 'start' | 'presets') => void }) {
  const { data, actions } = useRemote();
  const { agent, dashStatus, panels } = data;
  const now_ = situation(data);
  const { status, phase, driving } = now_;
  const [speed, setSpeed] = useState(data.status?.gameSpeed ?? 5);
  useEffect(() => { if (data.status?.gameSpeed != null) setSpeed(data.status.gameSpeed); }, [data.status?.gameSpeed]);
  const [now, setNow] = useState(Date.now());
  useEffect(() => { const timer = setInterval(() => setNow(Date.now()), 1000); return () => clearInterval(timer); }, []);

  const down = trouble(now_);
  const speedChanged = status?.gameSpeed != null && speed !== status.gameSpeed;
  // The Battle Report's line, without the coins the figures above already give.
  const report = keptReport(panels?.totals.report, !!status?.coinsEarnedText);

  return (
    <div className="screen">
      {status ? <Hero now={now_} wave={status.wave ?? dashStatus?.wave} /> : (
        <section className={'card hero ' + (down ? 'bad' : 'idle')}>
          <h2>{down ? down.title : phase === 'starting' ? 'Starting a capture…' : 'No capture running'}</h2>
          <p className="note">
            {down ? down.body
              : phase === 'starting' ? 'Waiting for the tool to say where the game is.'
              : agent?.lastExit ?? 'Start a run, or monitor the battle the game is already in.'}
          </p>
          {!down && phase === 'none' && <button type="button" className="button solid" onClick={() => go('start')}>Start a run</button>}
        </section>
      )}

      {status && (
        <>
          <div className="stats">
            <Stat big tone="coins" label={status.coinsEarnedText ? 'Coins earned' : 'Coins'} value={status.coinsEarnedText ?? status.coinsText ?? '–'} />
            <Stat big tone="coins" label="Coins / hour" value={status.coinsPerHour != null ? figure(status.coinsPerHour) : '–'} />
          </div>
          <div className="stats three">
            <Stat label="Cash" value={status.cashText ?? '–'} />
            <Stat tone="gems" label="Gems" value={status.gemsGained != null ? gained(status.gemsGained) : '–'} />
            <Stat label="Waves / hour" value={status.wavesPerHour != null ? count(status.wavesPerHour) : '–'} />
          </div>
          <p className="meta">
            <span>Battle {status.battle}</span>
            {status.startedAt && <span>running {duration(now - status.startedAt)}</span>}
            {keptFacts(dashStatus?.facts).map((fact) => <span key={fact}>{fact}</span>)}
            {status.relaunches > 0 && <span>{status.relaunches} {status.relaunches === 1 ? 'restart' : 'restarts'}</span>}
          </p>

          <Panel title="Controls" aside={!driving ? 'Watching only: the tool is not driving the game' : undefined}>
            {phase === 'paused'
              ? <button type="button" className="button go wide" onClick={() => actions.send('resume')}><PlayIcon />Resume</button>
              : <button type="button" className="button solid wide" disabled={phase !== 'running'} onClick={() => actions.send('pause')}><PauseIcon />Pause</button>}
            <div className="pair">
              <ConfirmButton
                label="End battle" tone="warn" disabled={!driving}
                question="End the battle in the game now? The round is over as if the tower had fallen." confirm="End the battle"
                onConfirm={() => actions.send('endBattle')}
              />
              <ConfirmButton
                label="Stop tool" tone="bad"
                question="Stop TowerCollect on the Mac? The game is left as it is; nothing more is recorded." confirm="Stop the tool"
                onConfirm={() => actions.send('stopTool')}
              />
            </div>
            <div className="rows">
              <Setting label="Game speed" hint={speedChanged ? `now ${speedText(status.gameSpeed!)}` : undefined}>
                {speedChanged && <button type="button" className="button" disabled={!driving} onClick={() => actions.send('setSpeed', { speed })}>Set</button>}
                <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={speedText} />
              </Setting>
              <Setting label="Auto-restart" hint="Retry the same tier when a battle ends">
                <Switch label="auto-restart" on={!!status.autoRestart} onChange={(on) => actions.send('setAutoRestart', { on })} />
              </Setting>
              <button type="button" className="setting" onClick={() => go('presets')}>
                <div><b>Card preset</b></div>
                <span className="value">{status.cardPreset ?? '–'}{status.cardPresetNext && status.cardPresetNext !== status.cardPreset ? ` → ${status.cardPresetNext}` : ''}<Chevron /></span>
              </button>
              <button type="button" className="setting" onClick={() => go('presets')}>
                <div><b>Upgrade preset</b></div>
                <span className="value">{status.upgradePreset ?? '–'}<Chevron /></span>
              </button>
            </div>
          </Panel>
        </>
      )}

      {status?.state === 'starting' && <Notice tone="info">Waiting for a battle. The tool starts one only from the game's Battle tab, the first along the bottom of its main menu; or start one in the game.</Notice>}

      {status && !panels && <><Skeleton height={180} /><Skeleton height={140} /></>}

      {status && panels && (
        <>
          <Panel title="This wave" aside={panels.modeNote}>
            {(panels.thisWave.chances ?? []).length > 0 && (
              <div className="chances">
                {panels.thisWave.chances.map((chance) => (
                  <span key={chance.name} className={(chance.lit ? 'lit ' : '') + (chance.zero ? 'zero' : '')}>
                    <em><i className="dot" style={{ background: enemyColour(chance.name) }} />{chance.name}</em>{chance.text}
                  </span>
                ))}
              </div>
            )}
            <dl className="facts-list rows">
              {panels.thisWave.elites && <div><dt>Elites</dt><dd style={{ color: colour('elite') }}>{panels.thisWave.elites}</dd></div>}
              {panels.thisWave.fleets && <div><dt>Fleets</dt><dd style={{ color: colour('fleet') }}>{panels.thisWave.fleets}</dd></div>}
              <div><dt>Speed</dt><dd className={panels.thisWave.speedLit ? 'lit' : ''}>{panels.thisWave.speed}</dd></div>
              <div><dt>Spawn rate</dt><dd className={panels.thisWave.rateLit ? 'lit' : ''}>{panels.thisWave.rate}</dd></div>
              <div><dt>Skips</dt><dd>{panels.thisWave.skips}</dd></div>
              {panels.thisWave.active && <div><dt>Active</dt><dd>{panels.thisWave.active}</dd></div>}
              {(panels.thisWave.lines ?? []).map((line, index) => {
                const facts = plainSpans(line.facts);
                return facts.length === 0 ? null : (
                  <div key={index}><dt>{line.label.charAt(0).toUpperCase() + line.label.slice(1)}</dt><dd>{facts.map((fact, at) => <span key={at}>{at > 0 && <span className="fact-gap"> · </span>}<Spans spans={[fact]} /></span>)}</dd></div>
                );
              })}
            </dl>
            {(panels.notes ?? []).map(plain).filter((note) => note !== '').map((note, index) => <p key={index} className="note">{note}</p>)}
          </Panel>

          <Panel title="Enemies" aside={panels.totals.note}>
            {panels.totals.none ? <EmptyState compact>No STATS reading yet.</EmptyState> : (
              <>
                <p className="totals-head"><b>{panels.totals.total}</b><span>{panels.totals.gain}</span><span>{panels.totals.ratio}</span></p>
                <ul className="totals rows">
                  {(panels.totals.rows ?? []).map((row) => (
                    <li key={row.name}>
                      <span><i className="dot" style={{ background: enemyColour(row.name) }} />{row.name}</span>
                      <b>{row.count}</b><em>{row.share}</em><em>{row.gain}</em>
                      <Sparkline values={row.spark} colour={enemyColour(row.name)} />
                    </li>
                  ))}
                </ul>
                {panels.totals.others && <p className="note">{panels.totals.others}</p>}
                {report && <p className="note">{report}</p>}
              </>
            )}
          </Panel>

          <Panel title="Events">
            {(panels.events ?? []).length === 0 ? <EmptyState compact>Nothing yet.</EmptyState> : (
              <ul className="events rows">
                {panels.events.slice(0, 14).map((event, index) => (
                  <li key={index} className={event.kind}><span>{event.wave != null ? count(event.wave) : ''}</span>{event.text}</li>
                ))}
              </ul>
            )}
          </Panel>

          <Panel title="Last waves"><Table table={panels.lastWaves} /></Panel>
        </>
      )}
    </div>
  );
}
