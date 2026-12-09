import { useEffect, useState } from 'react';
import { colour, palette } from '@towercollect/protocol';
import { Spans } from '../blocks/Spans';
import { Table } from '../blocks/Table';
import { abbreviated } from '../blocks/format';
import { useRemote } from '../remote';
import { ConfirmButton, Panel, Sparkline, Stepper, Switch, duration } from '../ui';

const tones: Record<string, string> = { capturing: 'good', paused: 'warn', starting: 'accent', stopping: 'warn', stopped: 'muted' };
const typeColours: Record<string, string> = { Basic: 'basic', Fast: 'fast', Tank: 'tank', Ranged: 'ranged', Boss: 'boss', Protector: 'protector' };

export function Live() {
  const { data, actions } = useRemote();
  const { agent, status, dashStatus, panels } = data;
  const online = !!agent?.online && data.connected;
  const running = online && !!status && status.state !== 'stopped' && (agent?.capture === 'running' || agent?.capture === 'starting' || agent?.capture === 'stopping');
  const driving = running && !!status?.driving;
  const [speed, setSpeed] = useState(status?.gameSpeed ?? 5);
  useEffect(() => { if (status?.gameSpeed != null) setSpeed(status.gameSpeed); }, [status?.gameSpeed]);
  const [now, setNow] = useState(Date.now());
  useEffect(() => { const timer = setInterval(() => setNow(Date.now()), 1000); return () => clearInterval(timer); }, []);

  const title = status?.tier != null ? `Tier ${status.tier}` : dashStatus?.title?.split(' · ')[0] ?? 'No run';
  const wave = status?.wave ?? dashStatus?.wave;
  const state = running ? status!.state : 'stopped';

  return (
    <div className="screen">
      <section className="hero">
        <div className="hero-top">
          <span className="pill" style={{ color: colour(tones[state]), borderColor: colour(tones[state]) }}>{state}</span>
          {running && status?.dissonant && <span className="pill" style={{ color: palette.elite, borderColor: palette.elite }}>dissonant{status.dissonant !== 'on' ? ` · no ${status.dissonant.toLowerCase()}` : ''}</span>}
          {status?.tournament && <span className="pill" style={{ color: palette.elite, borderColor: palette.elite }}>tournament</span>}
          {status?.recogniserFailing && <span className="pill" style={{ color: palette.bad, borderColor: palette.bad }}>reader failing</span>}
          {status && status.quiet > 0 && running && <span className="pill" style={{ color: palette.warn, borderColor: palette.warn }}>no new wave</span>}
        </div>
        <h1><span>{title}</span>{wave != null && <><b>·</b><span className="wave">Wave {wave.toLocaleString()}</span></>}</h1>
        {running && dashStatus?.facts && <p className="facts">{dashStatus.facts.map((fact, index) => <span key={index}>{fact}</span>)}</p>}
        {!running && agent?.lastExit && <p className="note">{agent.lastExit}</p>}
        {!online && <p className="reason">{data.connected ? 'The Mac agent is offline. Start it on the Mac (pnpm agent) to see and steer a run.' : 'No connection to the database.'}</p>}
      </section>

      {status && running && (
        <div className="figures">
          <div><label>cash</label><b>{status.cashText ?? '—'}</b></div>
          <div><label>{status.coinsEarnedText ? 'earned' : 'coins'}</label><b>{status.coinsEarnedText ?? status.coinsText ?? '—'}</b></div>
          <div><label>coins/h</label><b>{status.coinsPerHour != null ? abbreviated(status.coinsPerHour) : '—'}</b></div>
          <div><label>waves/h</label><b>{status.wavesPerHour != null ? Math.round(status.wavesPerHour) : '—'}</b></div>
          <div><label>gems</label><b>{status.gemsGained != null ? '+' + status.gemsGained : '—'}</b></div>
          <div><label>battle</label><b>{status.battle}</b></div>
          <div><label>running</label><b>{status.startedAt ? duration(now - status.startedAt) : '—'}</b></div>
          <div><label>restarts</label><b>{status.relaunches}</b></div>
        </div>
      )}

      <Panel title="Controls" aside={!online ? 'agent offline' : !running ? 'no capture running' : !driving ? 'not driving the game' : undefined}>
        <div className="controls">
          {state === 'paused'
            ? <button type="button" className="button solid good" disabled={!running} onClick={() => actions.send('resume')}>Resume</button>
            : <button type="button" className="button solid" disabled={!running || state !== 'capturing'} onClick={() => actions.send('pause')}>Pause</button>}
          <ConfirmButton
            label="End battle" tone="warn" disabled={!driving}
            question="End the battle in the game now? The round is over as if the tower had fallen." confirm="End the battle"
            onConfirm={() => actions.send('endBattle')}
          />
          <ConfirmButton
            label="Stop tool" tone="bad" disabled={!running}
            question="Stop TowerCollect on the Mac? The game is left as it is; nothing more is recorded." confirm="Stop the tool"
            onConfirm={() => actions.send('stopTool')}
          />
        </div>
        <div className="setting">
          <div><label>Game speed</label><small>now {status?.gameSpeed != null ? 'x' + status.gameSpeed.toFixed(1) : '—'}</small></div>
          <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={(value) => 'x' + value.toFixed(1)} />
          <button type="button" className="button" disabled={!driving || speed === status?.gameSpeed} onClick={() => actions.send('setSpeed', { speed })}>Set</button>
        </div>
        <div className="setting">
          <div><label>Auto-restart</label><small>retry the same tier when a battle ends</small></div>
          <Switch label="auto-restart" on={!!status?.autoRestart} disabled={!running} onChange={(on) => actions.send('setAutoRestart', { on })} />
        </div>
        <div className="presets-line">
          <span><label>cards</label>{status?.cardPreset ?? '—'}{status?.cardPresetNext && status.cardPresetNext !== status.cardPreset ? ` → ${status.cardPresetNext}` : ''}</span>
          <span><label>upgrades</label>{status?.upgradePreset ?? '—'}</span>
        </div>
      </Panel>

      {panels && (
        <>
          <Panel title="This wave" aside={panels.modeNote}>
            <div className="chances">
              {(panels.thisWave.chances ?? []).map((chance) => (
                <span key={chance.name} className={(chance.lit ? 'lit ' : '') + (chance.zero ? 'zero' : '')} style={{ borderColor: colour(typeColours[chance.name] ?? 'boss') }}>
                  <label style={{ color: colour(typeColours[chance.name] ?? 'boss') }}>{chance.name}</label>{chance.text}
                </span>
              ))}
            </div>
            <dl className="facts-list">
              {panels.thisWave.elites && <div><dt>elites</dt><dd style={{ color: palette.elite }}>{panels.thisWave.elites}</dd></div>}
              {panels.thisWave.fleets && <div><dt>fleets</dt><dd style={{ color: palette.fleet }}>{panels.thisWave.fleets}</dd></div>}
              <div><dt>speed</dt><dd className={panels.thisWave.speedLit ? 'lit' : ''}>{panels.thisWave.speed}</dd></div>
              <div><dt>spawn rate</dt><dd className={panels.thisWave.rateLit ? 'lit' : ''}>{panels.thisWave.rate}</dd></div>
              <div><dt>skips</dt><dd>{panels.thisWave.skips}</dd></div>
              {panels.thisWave.active && <div><dt>active</dt><dd>{panels.thisWave.active}</dd></div>}
              {(panels.thisWave.lines ?? []).map((line, index) => <div key={index}><dt>{line.label}</dt><dd>{(line.facts ?? []).map((fact, at) => <span key={at}>{at > 0 && <span className="fact-gap"> · </span>}<Spans spans={[fact]} /></span>)}</dd></div>)}
            </dl>
            {(panels.notes ?? []).map((note, index) => <p key={index} className="note">{note}</p>)}
          </Panel>

          <Panel title="Enemies" aside={panels.totals.note}>
            {panels.totals.none ? <p className="empty">no STATS reading yet</p> : (
              <>
                <p className="totals-head"><b>{panels.totals.total}</b><span>{panels.totals.gain}</span><span>{panels.totals.ratio}</span></p>
                <ul className="totals">
                  {(panels.totals.rows ?? []).map((row) => (
                    <li key={row.name}>
                      <span style={{ color: colour(typeColours[row.name] ?? 'boss') }}>{row.name}</span>
                      <b>{row.count}</b><em>{row.share}</em><em>{row.gain}</em>
                      <Sparkline values={row.spark} colour={colour(typeColours[row.name] ?? 'boss')} />
                    </li>
                  ))}
                </ul>
                {panels.totals.others && <p className="note">{panels.totals.others}</p>}
                {panels.totals.report && <p className="note">{panels.totals.report}</p>}
              </>
            )}
          </Panel>

          <Panel title="Events">
            {(panels.events ?? []).length === 0 ? <p className="empty">nothing yet</p> : (
              <ul className="events">
                {panels.events.slice(0, 14).map((event, index) => (
                  <li key={index} className={event.kind}><span>{event.wave != null ? event.wave : ''}</span>{event.text}</li>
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
