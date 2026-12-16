// What the Mac app says outside its window: the run's standing as the menu bar item's title, and
// an alert in the Notification Center when a battle ends, the capture stops or the reader fails.
// The alerts are the phone's own (agent.ts sends them by the phone link); while that link is on
// they are left to the phone, and while it is off they come here, so that one is told once.

import { useEffect, useRef } from 'react';
import type { RemoteData } from '../remote';
import { count, figure } from '../blocks/format';
import { situation, standing } from '../standing';
import type { MacData } from './macRemote';

export interface Alert { title: string; body: string }

/// The alerts due between two looks at the run: what has changed since the one before.
export function alertsBetween(before: { data: RemoteData; mac: MacData } | null, now: { data: RemoteData; mac: MacData }, since: number): Alert[] {
  if (!before) return [];
  const alerts: Alert[] = [];
  const seen = new Set(before.mac.events.map((event) => `${event.at} ${event.kind}`));
  for (const event of now.mac.events) {
    if (seen.has(`${event.at} ${event.kind}`) || event.at < since) continue;
    if (event.kind === 'battleEnded') alerts.push({ title: `TowerCollect: ${event.tier ? `Tier ${event.tier} ` : ''}battle ended`, body: event.title });
    if (event.kind === 'batteryLow') alerts.push({ title: 'TowerCollect: the Mac\'s battery is low', body: event.title });
    if (event.kind === 'tournamentHeld') alerts.push({ title: 'TowerCollect: the tournament waits', body: event.title });
    if (event.kind === 'relaunched') alerts.push({ title: 'TowerCollect: the capture was started again', body: event.title });
  }
  const was = before.mac.agent?.capture, is = now.mac.agent?.capture;
  if ((was === 'running' || was === 'stopping') && is === 'none') alerts.push({ title: 'TowerCollect: the capture has stopped', body: now.mac.agent?.lastExit ?? 'The capture tool is no longer running.' });
  if (!before.data.status?.recogniserFailing && now.data.status?.recogniserFailing) {
    alerts.push({ title: 'TowerCollect: text recognition is failing', body: 'The capture reads by glyph meanwhile and starts itself again if it does not come back.' });
  }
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
  const menu = menuState(data, mac);
  useEffect(() => {
    if (!inTheApp) return;
    void import('@tauri-apps/api/core').then(({ invoke }) => invoke('mac_tray', { text: menu.text, line: menu.line, running: menu.running, paused: menu.paused, away: menu.away })).catch(() => {});
  }, [menu.text, menu.line, menu.running, menu.paused, menu.away, inTheApp]);
  useEffect(() => {
    const now = { data, mac };
    const alerts = alertsBetween(last.current, now, began.current);
    last.current = now;
    if (!inTheApp || alerts.length === 0 || mac.agent?.phoneLink.status === 'on') return;
    void import('@tauri-apps/api/core').then(({ invoke }) => {
      for (const alert of alerts) void invoke('mac_notify', { title: alert.title, body: alert.body }).catch(() => {});
    });
  }, [data, mac, inTheApp]);
}
