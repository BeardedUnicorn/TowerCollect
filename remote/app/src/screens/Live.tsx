import { GoalCard } from '../GoalCard';
import { NextUp, StartAgain } from './Queue';
import { RunDoes } from './RunDoes';
import { plansOf } from '../plans';
import { useEffect, useState } from 'react';
import type { DashEvent, DashPanels, RunSummary } from '@towercollect/protocol';
import { Spans } from '../blocks/Spans';
import { Table } from '../blocks/Table';
import { count, duration, figure, gained, hours, speedText, when } from '../blocks/format';
import { gameCoinsPerHour, keptFacts, keptReport, modeWords, news, nothingRead, orUnread, plain, plainSpans, skipWords, wavesOnly } from '../blocks/plain';
import { runWords } from '../labels';
import { Labs, NextMoves } from '../account';
import { Building } from '../Building';
import { useRemote, waitingFor } from '../remote';
import { useSpeedPicked } from '../useSpeedPicked';
import { bestWaveOf, coinsOf, kindOf, kindWords, tabOf, tierOf, tournamentBest, usualOn, type Kind } from '../mac/runs';
import { captureTrouble, endBattleQuestion, offered, situation, trouble, type Situation, type Tone } from '../standing';
import { colour, enemyColour } from '../theme';
import { Chevron, ConfirmButton, EmptyState, Fold, HexBadge, Notice, Panel, PauseIcon, Pill, PlayIcon, Setting, Sparkline, SpeedStepper, Stat, Switch } from '../ui';

/// How the run stands, in one word or two and one tone: said once, at the top of the screen.
function state(now: Situation): { tone: Tone; word: string } {
  const status = now.status!;
  if (status.recogniserFailing) return { tone: 'bad', word: now.phase === 'paused' ? 'Paused · text recognition failing' : 'Text recognition failing' };
  if (now.phase === 'paused') return { tone: 'warn', word: runWords.paused };
  if (now.phase === 'stopping') return { tone: 'warn', word: runWords.stopping };
  if (now.phase === 'starting') return { tone: 'idle', word: runWords.starting };
  if (status.quiet >= 2) return { tone: 'bad', word: 'Stalled · no new wave' };
  if (status.quiet === 1) return { tone: 'warn', word: 'Capturing · no new wave' };
  return { tone: 'good', word: runWords.capturing };
}

/// Since when (by the database's clock) the Mac's alerts have not reached the phones: in whole
/// minutes, said again as each goes by.
function AlertsUnsent({ since, clockOffset }: { since: number; clockOffset: number }) {
  const [now, setNow] = useState(Date.now());
  useEffect(() => { const timer = setInterval(() => setNow(Date.now()), 60_000); return () => clearInterval(timer); }, []);
  const minutes = Math.max(0, Math.floor((now + clockOffset - since) / 60_000));
  return <Notice>Alerts have not reached this phone for {hours(minutes * 60_000)}. The Mac's log says why.</Notice>;
}

/// How far the battle has come beside the best there has been of its kind.
function OfBest({ wave, best }: { wave: number; best: number }) {
  const newBest = wave >= best;
  return (
    <div className="of-best">
      <div role="img" aria-label={newBest ? 'the best wave yet' : `wave ${count(wave)} of your best, ${count(best)}`}><i className={newBest ? 'best' : ''} style={{ width: `${Math.min(100, (100 * wave) / best)}%` }} /></div>
      <small>{newBest ? 'Your best yet' : `of your best, ${count(best)}`}</small>
    </div>
  );
}

/// The run in hand: how it stands, its tier and its wave, and how long it has been going.
function Hero({ now, wave, best }: { now: Situation; wave: number | null | undefined; best: number | null }) {
  const status = now.status!;
  const { tone, word } = state(now);
  const wrong = captureTrouble(status.quiet, !!status.recogniserFailing);
  const [at, setAt] = useState(Date.now());
  useEffect(() => { const timer = setInterval(() => setAt(Date.now()), 1000); return () => clearInterval(timer); }, []);
  return (
    <section className={'card hero ' + tone}>
      <div className="pills">
        <Pill tone={tone} dot pulse={tone === 'good'}>{word}</Pill>
        {status.dissonant && <Pill tone="gems">Dissonant{status.dissonant !== 'on' ? ` · ${status.dissonant} disabled` : ''}</Pill>}
        {status.tournament && <Pill tone="info">{status.league ? `${status.league} League` : 'Tournament'}</Pill>}
      </div>
      <div className="hero-main">
        <HexBadge label="Tier" value={status.tier != null ? `${status.tier}${status.tournament ? '+' : ''}` : '–'} />
        <div className="hero-wave"><span className="label">Wave</span><b>{wave != null ? count(wave) : '–'}</b></div>
      </div>
      {wrong && <p className={'hero-trouble ' + wrong.tone}>{wrong.text}</p>}
      {wave != null && best != null && best > 0 && <OfBest wave={wave} best={best} />}
      {status.tournament && (status.heatNextWave != null || status.heatConditions != null || status.rank != null) && (
        <p className="meta heat">
          {status.rank != null && <span>Rank {status.rank}</span>}
          {status.heatNextWave != null && <span>heat steps up at wave {count(status.heatNextWave)}</span>}
          {status.heatConditions != null && <span>{status.heatConditions} {status.heatConditions === 1 ? 'condition' : 'conditions'}</span>}
          {status.heatChange && <span>{status.heatChange}</span>}
        </p>
      )}
      <p className="meta">
        {status.battle > 1 && <span>Battle {status.battle}</span>}
        {status.startedAt && <span>running {duration(at - status.startedAt)}</span>}
        {status.relaunches > 0 && <span>{status.relaunches} {status.relaunches === 1 ? 'restart' : 'restarts'}</span>}
      </p>
    </section>
  );
}

/// What an event says. A long one (the perks the game listed, a dozen of them) is folded to two
/// lines, so it does not push the others off the screen; a press opens it, and folds it again.
const longEvent = 110;
function Said({ text }: { text: string }) {
  const [open, setOpen] = useState(false);
  if (text.length <= longEvent) return <>{text}</>;
  return <button type="button" className={'said' + (open ? '' : ' folded')} aria-expanded={open} onClick={() => setOpen(!open)}>{text}</button>;
}

export function Events({ events }: { events: DashEvent[] }) {
  // By what each is, not where it is: a new event at the head must not open or fold another, nor must
  // the oldest going from a list that is of the newest few. (Of two that are the same, by how many stand
  // under it.)
  const under = new Map<string, number>();
  const keys = [...events].reverse().map((event) => {
    const said = `${event.wave ?? ''}:${event.text}`, times = under.get(said) ?? 0;
    under.set(said, times + 1);
    return `${said}:${times}`;
  }).reverse();
  return (
    <ul className="events rows">
      {events.map((event, index) => (
        <li key={keys[index]} className={event.kind + (event.text.trimStart().startsWith('◆') ? ' gem' : '') + (event.routine ? ' routine' : '')}><span>{event.wave != null ? <><em>Wave </em>{count(event.wave)}</> : ''}</span><Said text={event.text} /></li>
      ))}
    </ul>
  );
}

/// The wave in hand: its chances, elites and fleets, speed, spawn rate and skips, and the run's lines.
export function ThisWave({ panels, title = 'This wave' }: { panels: DashPanels; title?: string }) {
  const none = nothingRead(panels.thisWave);
  return (
      <Panel title={title} aside={modeWords(panels.modeNote)}>
        {none && <p className="note">Not read yet: the first wave read fills this in.</p>}
        {!none && (panels.thisWave.chances ?? []).length > 0 && (
          <div className="chances">
            {panels.thisWave.chances.map((chance) => (
              <span key={chance.name} className={(chance.lit ? 'lit ' : '') + (chance.zero ? 'zero' : '')}>
                <em><i className="dot" style={{ background: enemyColour(chance.name) }} />{chance.name}</em>{chance.text.trim() === '?' ? '–' : chance.text}
              </span>
            ))}
          </div>
        )}
        <dl className="facts-list rows">
          {!none && panels.thisWave.elites && <div><dt>Elites</dt><dd style={{ color: colour('elite') }}>{orUnread(panels.thisWave.elites)}</dd></div>}
          {!none && panels.thisWave.fleets && <div><dt>Fleets</dt><dd style={{ color: colour('fleet') }}>{orUnread(panels.thisWave.fleets)}</dd></div>}
          {!none && <div><dt>Speed</dt><dd className={panels.thisWave.speedLit ? 'lit' : ''}>{orUnread(panels.thisWave.speed)}</dd></div>}
          {!none && <div><dt>Spawn rate</dt><dd className={panels.thisWave.rateLit ? 'lit' : ''}>{orUnread(panels.thisWave.rate)}</dd></div>}
          {!none && <div><dt>Skips</dt><dd>{skipWords(panels.thisWave.skips)}</dd></div>}
          {panels.thisWave.active && <div><dt>Active</dt><dd>{panels.thisWave.active}</dd></div>}
          {(panels.thisWave.lines ?? []).map((line, index) => {
            const said = plainSpans(line.facts);
            return said.length === 0 ? null : (
              <div key={index}><dt>{line.label.charAt(0).toUpperCase() + line.label.slice(1)}</dt><dd>{said.map((fact, at) => <span key={at}>{at > 0 && <span className="fact-gap"> · </span>}<Spans spans={[fact]} /></span>)}</dd></div>
            );
          })}
        </dl>
        {(panels.notes ?? []).map(plain).filter((note) => note !== '').map((note, index) => <p key={index} className="note">{note}</p>)}
      </Panel>
  );
}

/// The enemies the battle has counted, by type, with each type's share and what the last wave added.
export function Enemies({ panels, report, title = 'Enemies' }: { panels: DashPanels; report: string; title?: string }) {
  return (
      <Panel title={title} aside={panels.totals.note}>
        {panels.totals.none ? <EmptyState compact>No STATS reading yet.</EmptyState> : (
          <>
            {/* (How many come for each unit of the spawn rate is for who asks: it is said on hover.) */}
            <p className="totals-head" title={panels.totals.ratio ? `Enemies for the spawn rate: ${panels.totals.ratio}` : undefined}><b>{panels.totals.total}</b><span>{panels.totals.gain}</span></p>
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
  );
}

/// What the run keeps for the record: the wave's own figures, the enemies it has counted, all that
/// has happened, and the last waves one by one.
function WaveData({ panels, facts, report }: { panels: DashPanels; facts: string[]; report: string }) {
  return (
    <>
      {facts.length > 0 && <p className="meta">{facts.map((fact) => <span key={fact}>{fact}</span>)}</p>}
      <ThisWave panels={panels} />
      <Enemies panels={panels} report={report} />
      <Panel title="All events">
        {(panels.events ?? []).length === 0 ? <EmptyState compact>Nothing yet.</EmptyState> : <Events events={panels.events} />}
      </Panel>

      <Panel title="Last waves"><Table table={wavesOnly(panels.lastWaves)} /></Panel>
    </>
  );
}

/// The last run there was, where none is on: what it came to, and the way to it.
function LastRun({ run, onOpen }: { run: RunSummary; onOpen: () => void }) {
  const battle = run.battles.at(-1), coins = coinsOf(run);
  if (!battle) return null;
  return (
    <button type="button" className="card last-run" onClick={onOpen}>
      <span><small>Last run · {when(run.lastAt)}</small><b>{kindWords(kindOf(run), tierOf(run))} · wave {count(bestWaveOf(run))}</b></span>
      {coins != null && <strong>{figure(coins)}</strong>}
      <Chevron />
    </button>
  );
}

export function Live({ go }: { go: (tab: 'start' | 'history') => void }) {
  const { data, actions } = useRemote();
  const { agent, dashStatus, panels } = data;
  const plans = plansOf(agent);
  // (The game's own, over the whole battle; else what the capture has seen, which says so.)
  const perHour = gameCoinsPerHour(panels?.totals.report);
  const now_ = situation(data);
  const { status, phase, driving } = now_;
  const may = offered(now_, plans.queue.entries.length > 0);
  const picked = useSpeedPicked(data.status?.gameSpeed);
  const waiting = (type: Parameters<typeof waitingFor>[1]) => waitingFor(data.commands, type);

  const down = trouble(now_);
  // What is usual is of whole runs: the phone is not sent a battle's course, so it is said as that and not as a
  // share at this wave (the Mac says it by the wave).
  const kind: Kind = status?.dissonant ? { kind: 'dissonant', tab: tabOf(status.dissonant) } : { kind: 'battle' };
  const usual = status && !status.tournament ? usualOn(data.history, status.tier ?? null, { kind }) : null;
  const best = status?.tournament ? tournamentBest(data.history, data.catalog?.tournament)?.wave?.wave ?? null : usual?.bestWave ?? null;
  const last = data.history.find((run) => run.battles.length > 0);
  const newest = news(panels?.events).slice(0, 5);

  return (
    <div className="screen">
      {status ? <Hero now={now_} wave={status.wave ?? dashStatus?.wave} best={best} /> : (
        <section className={'card hero ' + (down ? 'bad' : 'idle')}>
          <h2>{down ? down.title : phase === 'starting' ? 'Starting a capture…' : 'No capture running'}</h2>
          {!down && phase === 'starting' && agent?.buildingSince != null ? <Building since={agent.buildingSince} /> : (
            <p className="note">
              {down ? down.body
                : phase === 'starting' ? 'Waiting for the capture to find the game.'
                : agent?.lastExit ?? 'Start a run, or record the battle the game is already in.'}
            </p>
          )}
          {!down && phase === 'none' && agent?.idleSince != null && <p className="note">No battle has been on since {when(agent.idleSince).replace(/^(Today|Yesterday)/, (day) => day.toLowerCase())}.</p>}
          {down && agent?.lastSeen != null && now_.link === 'offline' && <p className="note">Last heard {when(agent.lastSeen).replace(/^(Today|Yesterday)/, (day) => day.toLowerCase())}. This screen goes on by itself once the Mac is back.</p>}
          {now_.link === 'disconnected' && <button type="button" className="button" onClick={() => window.location.reload()}>Try again</button>}
          {!down && phase === 'none' && <StartAgain queue={plans.queue} onStart={() => go('start')} />}
        </section>
      )}
      {!status && phase === 'none' && last && <LastRun run={last} onOpen={() => go('history')} />}

      <NextUp queue={plans.queue} status={now_.status} on={phase !== 'none'} onOpen={() => go('start')} />

      {/* (While the Mac is offline that says more.) */}
      {agent?.online && agent.pushFailingSince != null && <AlertsUnsent since={agent.pushFailingSince} clockOffset={data.clockOffset} />}

      {status?.state === 'starting' && <Notice tone="info">Waiting for a battle. The capture starts one only from the game's Battle tab, the first along the bottom of its main menu; or start one in the game.</Notice>}

      {status && (
        <>
          <div className="stats">
            <Stat big tone="coins" label={status.coinsEarnedText ? 'Coins earned' : 'Coins'} value={status.coinsEarnedText ?? status.coinsText ?? '–'} />
            <Stat big tone="coins" label="Coins / hour" value={perHour ?? (status.coinsPerHour != null ? figure(status.coinsPerHour) : '–')} sub={perHour == null && status.coinsPerHour != null ? 'since capture began' : usual?.perHour != null ? `a usual run ${figure(usual.perHour)}` : undefined} />
            <Stat tone="cells" label="Cells" value={status.cellsEarned != null ? figure(status.cellsEarned) : '–'} />
            <Stat tone="gems" label="Gems" value={status.gemsGained != null ? gained(status.gemsGained) : '–'} />
          </div>

          <section className="card">
            {!driving && <p className="note">Watching only: the capture does not play the game.</p>}
            {phase === 'paused' ? <button type="button" className={'button go wide' + (waiting('resume') ? ' busy' : '')} disabled={waiting('resume')} aria-busy={waiting('resume') || undefined} onClick={() => actions.send('resume')}><PlayIcon />{waiting('resume') ? 'Resuming…' : 'Resume'}</button>
              : <button type="button" className={'button wide' + (waiting('pause') ? ' busy' : '')} disabled={phase !== 'running' || waiting('pause')} aria-busy={waiting('pause') || undefined} onClick={() => actions.send('pause')}><PauseIcon />{waiting('pause') ? 'Pausing…' : 'Pause'}</button>}
            <div className="rows">
              <Setting label="Game speed" hint={picked.changed ? `now ${speedText(status.gameSpeed!)}` : undefined}>
                {/* (Its place is kept while there is nothing to set: it pushed the row about under the finger as it came.) */}
                <button
                  type="button" className={'button set-speed' + (waiting('setSpeed') ? ' busy' : '')} style={picked.changed || waiting('setSpeed') ? undefined : { visibility: 'hidden' }}
                  disabled={!may.speed || !picked.changed || waiting('setSpeed')} aria-busy={waiting('setSpeed') || undefined} onClick={() => { picked.sent(); actions.send('setSpeed', { speed: picked.speed }); }}
                >Set</button>
                <SpeedStepper value={picked.speed} top={status.gameSpeedTop} onChange={picked.pick} />
              </Setting>
              <Fold label="More controls">
                <div className={waiting('setAutoRestart') ? 'busy' : undefined}>
                  <Setting label="Auto-restart" hint={may.autoRestartWhy ?? 'Retry the same tier when a battle ends'}>
                    <Switch label="auto-restart" on={!!status.autoRestart} disabled={!may.autoRestart || waiting('setAutoRestart')} onChange={(on) => actions.send('setAutoRestart', { on })} />
                  </Setting>
                </div>
                {status.collect != null && (
                  <div className={waiting('setCollection') ? 'busy' : undefined}>
                    <Setting label="Every wave" hint={status.collectWhy ?? (status.collect === 'lean' ? 'A full film every so many waves' : 'Every wave is filmed')}>
                      <Switch label="every wave" on={(status.collectAsked ?? status.collect) === 'full'} disabled={!may.collection || waiting('setCollection')} onChange={(on) => actions.send('setCollection', { name: on ? 'full' : 'auto' })} />
                    </Setting>
                  </div>
                )}
                <RunDoes />
                <div className="pair">
                  <ConfirmButton
                    label="End battle" tone="warn" disabled={!may.endBattle} busy={waiting('endBattle')}
                    title={may.endBattleWhy ?? undefined} question={'End the battle now? ' + endBattleQuestion} confirm="End the battle"
                    onConfirm={() => actions.send('endBattle')}
                  />
                  <ConfirmButton
                    label="Stop capture" tone="bad" busy={waiting('stopTool')}
                    title="Stop the capture?" question="It writes what it has read and ends. The game is left as it is, and nothing more is recorded." confirm="Stop the capture"
                    onConfirm={() => actions.send('stopTool')}
                  />
                </div>
              </Fold>
            </div>
          </section>

          {newest.length > 0 && <Panel title="Events"><Events events={newest} /></Panel>}

          {panels && (
            <Fold cards label="Wave data" hint="Enemies, chances and the last waves">
              <WaveData
                panels={panels}
                facts={[
                  ...(status.cashText ? [`${status.cashText} cash`] : []),
                  ...(status.wavesPerHour != null ? [`${count(status.wavesPerHour)} waves an hour`] : []),
                  ...keptFacts(dashStatus?.facts),
                ]}
                // (Without the coins the figures above already give.)
                report={keptReport(panels.totals.report, !!status.coinsEarnedText)}
              />
            </Fold>
          )}
        </>
      )}

      <Labs account={data.catalog?.account} now={Date.now()} />
      <NextMoves account={data.catalog?.account} standing={data.catalog?.tournament} saving={plans.known && agent?.online ? { goal: plans.goal?.name ?? null, save: (name, coins) => actions.send('setGoal', { goal: { name, coins } }) } : undefined} />
      {plans.known && <GoalCard title="Saving for" goal={plans.goal} actions={actions} online={!!agent?.online} />}
    </div>
  );
}
