// What the Mac app says outside its window: the run's standing as the menu bar item's title, and
// an alert in the Notification Center when a battle ends, the capture stops or the reader fails.
// The alerts are the phone's own (agent.ts sends them by the phone link); while that link is on
// they are left to the phone, and while it is off they come here, so that one is told once.

import { useEffect, useRef } from 'react';
import { outageNews, type Outage } from '@towercollect/protocol/outage';
import { sleepIsNews, sleptTitle } from '@towercollect/protocol/sleep';
import { boostNews, labNews, type BoostTold } from '@towercollect/protocol/account';
import { idleBody, idleTitle } from '@towercollect/protocol/idle';
import { alertWanted, presetNotSetTitle, type AlertKind } from '@towercollect/protocol/plans';
import type { RemoteData } from '../remote';
import { count, duration, figure } from '../blocks/format';
import { situation, standing } from '../standing';
import type { MacData } from './macRemote';

/// `kind` is what it is told or held back by (the settings' choices: protocol's plans.ts).
export interface Alert { kind: AlertKind; title: string; body: string }

/// The alerts due between two looks at the run: what has changed since the one before. `outage` is the
/// recognition outage in hand, kept from one asking to the next: it is said as it begins and as it
/// ends, and the starts inside it are not (`outageNews`, which the phones' alerts go by too). `boosts`
/// is the lab speed-ups whose end has been said, kept the same way.
export function alertsBetween(before: { data: RemoteData; mac: MacData } | null, now: { data: RemoteData; mac: MacData }, since: number, outage: { current: Outage | null } = { current: null }, at = Date.now(), boosts: { current: BoostTold[] } = { current: [] }): Alert[] {
  if (!before) return [];
  const alerts: Alert[] = [];
  const outageSeen = (what: 'failing' | 'relaunched' | 'reading') => {
    const was = outage.current, news = outageNews(was, what, at);
    outage.current = news.outage;
    if (news.say === 'out') alerts.push({ kind: 'reading', title: 'TowerCollect: text recognition is out', body: 'The capture reads by glyph meanwhile, and is started again until it reads: nothing needs doing.' });
    else if (news.say === 'back' && was) alerts.push({ kind: 'reading', title: 'TowerCollect: reading again', body: `Text recognition is back after ${duration(at - was.since)}.` });
  };
  const seen = new Set(before.mac.events.map((event) => `${event.at} ${event.kind}`));
  for (const event of now.mac.events) {
    if (seen.has(`${event.at} ${event.kind}`) || event.at < since) continue;
    if (event.kind === 'battleEnded') alerts.push({ kind: 'battle', title: `TowerCollect: ${event.tier ? `Tier ${event.tier} ` : ''}battle ended`, body: event.title });
    if (event.kind === 'batteryLow') alerts.push({ kind: 'power', title: 'TowerCollect: the Mac\'s battery is low', body: event.title });
    if (event.kind === 'presetNotSet') alerts.push({ kind: 'capture', title: presetNotSetTitle, body: event.title });
    if (event.kind === 'tournamentHeld') alerts.push({ kind: 'tournament', title: 'TowerCollect: the tournament waits', body: event.title });
    // (Each sleep is held to the one before it, told or not.)
    if (event.kind === 'slept') {
      const last = now.mac.events.filter((other) => other.kind === 'slept' && other.at < event.at).at(-1);
      if (sleepIsNews(last?.at ?? null, event)) alerts.push({ kind: 'power', title: sleptTitle, body: event.title });
    }
    if (event.kind !== 'relaunched') continue;
    if (event.reason === 'recognition') outageSeen('relaunched');
    else alerts.push({ kind: 'capture', title: 'TowerCollect: the capture was started again', body: event.title });
  }
  // (The first account heard of says nothing of what has changed.)
  const account = now.data.catalog?.account;
  if (before.data.catalog?.account && account) alerts.push(...labNews(before.data.catalog.account, account).map((news) => ({ kind: 'labs' as const, title: news.title, body: news.body })));
  const ending = boostNews(account, boosts.current, at);
  boosts.current = ending.told;
  if (ending.news) alerts.push({ kind: 'labs', title: ending.news.title, body: ending.news.body });
  // (The agent has told of it once, and says since when.)
  const idle = now.mac.agent?.idleSince;
  if (idle != null && before.mac.agent && before.mac.agent.idleSince == null) alerts.push({ kind: 'idle', title: idleTitle, body: idleBody(idle) });
  // (The agent says when, and keeps what it has told: an app just opened is told of what comes after.)
  const open = now.mac.agent?.tournamentNews;
  if (open && before.mac.agent && before.mac.agent.tournamentNews?.at !== open.at) alerts.push({ kind: 'tournament', title: open.title, body: open.body });
  // (The queue waits for a word from the player: the agent says why.)
  const waits = now.mac.agent?.plans?.queue?.waiting;
  if (waits && before.mac.agent && !before.mac.agent.plans?.queue?.waiting && (before.mac.agent.plans?.queue?.entries ?? []).length > 0) alerts.push({ kind: 'capture', title: 'TowerCollect: the queue waits', body: `${waits[0].toUpperCase()}${waits.slice(1)}. Press Continue to go on with it.` });
  const was = before.mac.agent?.capture, is = now.mac.agent?.capture;
  if ((was === 'running' || was === 'stopping') && is === 'none') alerts.push({ kind: 'capture', title: 'TowerCollect: the capture has stopped', body: now.mac.agent?.lastExit ?? 'The capture tool is no longer running.' });
  // (An outage ends with the capture it was in: the next capture's is told afresh.)
  if (is === 'none') outage.current = null;
  const status = now.data.status;
  if (status?.recogniserFailing) { if (!before.data.status?.recogniserFailing) outageSeen('failing'); }
  else if (status?.state === 'capturing' && status.wave != null) outageSeen('reading');
  return alerts;
}

/// How the run stands for the menu bar: the item's title, short, with a sign for the state (a dot
/// capturing, bars paused, a warning in trouble); the line at the top of its menu, at more length;
/// and what can be asked of the run just now.
export interface MenuState { text: string; line: string; running: boolean; paused: boolean; away: boolean }

export function menuState(data: RemoteData, mac: MacData): MenuState {
  const away = (mac.frames.status?.scope ?? '') !== '';
  if (!mac.link.up) return { text: '⚠ Agent not reached', line: 'The agent is not reached', running: false, paused: false, away: false };
  const now = situation(data);
  const status = now.status;
  if (!status) {
    const starting = now.phase === 'starting';
    return { text: starting ? '○ Starting' : 'TowerCollect', line: starting ? 'A capture is starting' : 'No capture running', running: false, paused: false, away };
  }
  const where = status.tier != null ? `T${status.tier}${status.tournament ? '+' : ''}` + (status.wave != null ? ` · ${count(status.wave)}` : '') : standing(data).text;
  const paused = status.state === 'paused';
  const trouble = status.recogniserFailing || status.quiet >= 2;
  const sign = trouble ? '⚠' : paused ? '❙❙' : '●';
  const long = standing(data).text + (status.coinsPerHour != null ? ` · ${figure(status.coinsPerHour)}/h` : '');
  return { text: `${sign} ${where}`, line: long, running: now.phase === 'running' || paused, paused, away };
}

/// In the Mac app: the menu bar's title kept to the run, and the alerts said while the phone link is off.
export function useMacAlerts(data: RemoteData, mac: MacData, inTheApp: boolean) {
  const began = useRef(Date.now());
  const last = useRef<{ data: RemoteData; mac: MacData } | null>(null);
  const outage = useRef<Outage | null>(null);
  const boosts = useRef<BoostTold[]>([]);
  const menu = menuState(data, mac);
  useEffect(() => {
    if (!inTheApp) return;
    void import('@tauri-apps/api/core').then(({ invoke }) => invoke('mac_tray', { text: menu.text, line: menu.line, running: menu.running, paused: menu.paused, away: menu.away })).catch(() => {});
  }, [menu.text, menu.line, menu.running, menu.paused, menu.away, inTheApp]);
  useEffect(() => {
    const now = { data, mac };
    const alerts = alertsBetween(last.current, now, began.current, outage, Date.now(), boosts);
    last.current = now;
    const wanted = alerts.filter((alert) => alertWanted(mac.agent?.plans?.alerts, alert.kind));
    if (!inTheApp || wanted.length === 0 || mac.agent?.phoneLink.status === 'on') return;
    void import('@tauri-apps/api/core').then(({ invoke }) => {
      for (const alert of wanted) void invoke('mac_notify', { title: alert.title, body: alert.body }).catch(() => {});
    });
  }, [data, mac, inTheApp]);
}
