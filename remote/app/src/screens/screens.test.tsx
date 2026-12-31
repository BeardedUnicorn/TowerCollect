import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { act, useState } from 'react';
import { afterEach, expect, test, vi } from 'vitest';
import type { AgentState, RemoteStatus, WidgetSummary } from '@towercollect/protocol';
import { standing } from '../App';
import { RemoteContext, emptyData, type Remote, type RemoteData } from '../remote';
import { History, TotalsCard, type HistoryPlace } from './History';
import { Live } from './Live';
import { RunDoes } from './RunDoes';
import { Start } from './Start';
import { readWithout } from '../collect';

afterEach(() => { cleanup(); localStorage.clear(); });

/// Opens a row of the presets, which are closed until they are wanted.
const unfold = (name: RegExp) => fireEvent.click(screen.getByRole('button', { name }));
/// One of the choices of cards, by its name.
const card = (name: string) => [...document.querySelectorAll('.choices.cards button')].find((each) => each.querySelector('span')?.textContent === name) as HTMLButtonElement;
const workshop = (name: string) => [...document.querySelectorAll('.choices.workshop button')].find((each) => each.querySelector('span')?.textContent === name) as HTMLButtonElement;

/// History with its place kept, as the app keeps it.
function HistoryAlone() {
  const [place, setPlace] = useState<HistoryPlace>({ open: null, all: false });
  return <History onOpen={() => {}} place={place} onPlace={setPlace} />;
}

const now = 1_800_000_000_000;
const agent: AgentState = { online: true, lastSeen: now, host: 'mac', version: 1, capture: 'running' };
const status: RemoteStatus = {
  v: 1, mode: 'capture', state: 'capturing', folder: 'out/x', startedAt: now - 60_000, updatedAt: now, tier: 7, wave: 1383, battle: 1,
  cashText: null, coinsText: null, coinsPerHour: null, wavesPerHour: null, gameSpeed: 5, autoRestart: true, cardPreset: 'DISSONANT',
  upgradePreset: null, gemsGained: 0, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true,
};
const widget: WidgetSummary = {
  run: null,
  today: { coins: 544.82e6, cells: 240, gems: 5, capturedMs: 2 * 3600_000 + 5 * 60_000, battles: 2 },
  week: { coins: 19.6e9, cells: 1450, gems: 19, capturedMs: 30 * 3600_000, battles: 9 },
  at: now,
};

const sent: Array<[string, unknown]> = [];
function remote(data: Partial<RemoteData>): Remote {
  const actions = { send(type: string, args?: unknown) { sent.push([type, args]); }, requestView() {}, leaveView() {}, verifyAgain() {}, async allowSpeedWidget() {}, async stopSpeedWidget() {}, signOut() {} };
  return { data: { ...emptyData, access: 'ok', connected: true, ...data }, actions, user: null };
}

test('the header says how the Mac and the capture stand', () => {
  expect(standing({ ...emptyData, connected: false })).toEqual({ tone: 'bad', text: 'No connection' });
  expect(standing({ ...emptyData, connected: true, agent: { ...agent, online: false, lastSeen: now - 120_000 } }, now).text).toBe('Mac offline · seen 2m ago');
  expect(standing({ ...emptyData, connected: true, agent: { ...agent, capture: 'none' } })).toEqual({ tone: 'idle', text: 'No capture running' });
  expect(standing({ ...emptyData, connected: true, agent, status })).toEqual({ tone: 'good', text: 'Tier 7 · Wave 1,383' });
  expect(standing({ ...emptyData, connected: true, agent, status: { ...status, state: 'paused' } }).tone).toBe('warn');
});

test('Live says how long alerts have not reached the phone, while the Mac is online to say it', () => {
  const since = Date.now() - (8 * 3600_000 + 37 * 60_000);
  const said = (state: Partial<AgentState>) => {
    const { unmount } = render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'none', ...state } })}><Live go={() => {}} /></RemoteContext.Provider>);
    const text = screen.queryByText(/^Alerts have not reached/)?.textContent ?? null;
    unmount();
    return text;
  };
  expect(said({ pushFailingSince: since })).toBe('Alerts have not reached this phone for 8h 37m. The Mac\'s log says why.');
  expect(said({ pushFailingSince: null })).toBeNull();
  expect(said({})).toBeNull();
  expect(said({ online: false, pushFailingSince: since })).toBeNull();
});

test('how long alerts have not reached the phone goes by the server\'s clock, and moves on by the minute', () => {
  vi.useFakeTimers({ now });
  try {
    // The phone's clock is an hour behind the server's, which stamped when the alerts stopped.
    const offset = 3600_000;
    const data = { agent: { ...agent, capture: 'none' as const, pushFailingSince: now + offset - 12 * 60_000 }, clockOffset: offset };
    render(<RemoteContext.Provider value={remote(data)}><Live go={() => {}} /></RemoteContext.Provider>);
    const said = () => screen.queryByText(/^Alerts have not reached/)?.textContent;
    expect(said()).toBe('Alerts have not reached this phone for 12m. The Mac\'s log says why.');
    act(() => { vi.advanceTimersByTime(60_000); });
    expect(said()).toBe('Alerts have not reached this phone for 13m. The Mac\'s log says why.');
  } finally {
    vi.useRealTimers();
  }
});

test('the totals card shows today, yesterday and the week', () => {
  const yesterday = { coins: 18.42e9, cells: 26_300, gems: 414, capturedMs: 21 * 3600_000, battles: 11 };
  const { rerender } = render(<TotalsCard widget={{ ...widget, yesterday }} now={now} />);
  expect(screen.getByText('Yesterday')).toBeTruthy();
  for (const figure of ['18.42B', '26.30K', '+414', '21h 00m']) expect(screen.getByText(figure)).toBeTruthy();
  // An agent too old to say it leaves it out.
  rerender(<TotalsCard widget={widget} now={now} />);
  expect(screen.queryByText('Yesterday')).toBeNull();
  // When the figures are from is said only once they are old.
  expect(screen.queryByText(/as of/)).toBeNull();
  rerender(<TotalsCard widget={widget} now={now + 20 * 60_000} />);
  expect(screen.getByText('as of 20m ago')).toBeTruthy();
  expect(screen.getByText('544.82M')).toBeTruthy();
  expect(screen.getByText('19.60B')).toBeTruthy();
  expect(screen.getByText('2h 05m')).toBeTruthy();
  expect(screen.getByText('30h 00m')).toBeTruthy();
});

test('history waits to be heard before it says there are no runs', () => {
  const { rerender, container } = render(<RemoteContext.Provider value={remote({})}><HistoryAlone /></RemoteContext.Provider>);
  expect(screen.queryByText(/No runs yet/)).toBeNull();
  expect(container.querySelectorAll('.skeleton').length).toBe(2);
  rerender(<RemoteContext.Provider value={remote({ historyLoaded: true })}><HistoryAlone /></RemoteContext.Provider>);
  expect(screen.getByText(/No runs yet/)).toBeTruthy();
});

test('cards and a Workshop preset chosen in a battle are for the one described, and nothing is sent', () => {
  sent.length = 0;
  const catalog = { cardPresets: ['Farm', 'Push'], cardPreset: 'Farm', workshopPresets: ['Farm', 'Dissonant'], workshopPreset: 'Farm', upgradePresets: [], tier: 7, updatedAt: now };
  // (The tool holds Push for a battle of the queue: that is not what the battle in hand has.)
  render(<RemoteContext.Provider value={remote({ agent, status: { ...status, cardPreset: 'Farm', workshopPreset: 'Farm', cardPresetNext: 'Push' }, catalog })}><Start /></RemoteContext.Provider>);
  expect(screen.getByText('for the battle you queue')).toBeTruthy();
  unfold(/^Cards/);
  expect(card('Farm').className).toContain('chosen');
  expect(card('Farm').textContent).toContain('in use now');
  fireEvent.click(card('Push'));
  expect(card('Push').className).toContain('chosen');
  expect(card('Farm').textContent).toContain('in use now');
  unfold(/^Workshop/);
  fireEvent.click(workshop('Dissonant'));
  expect(screen.getAllByText('Set before the battle starts').length).toBe(2);
  expect(screen.queryByRole('button', { name: 'Set in the game now' })).toBeNull();
  expect(sent).toEqual([]);
});

test('with no battle in hand a preset is chosen first, and set in the game by a button of its own or as the run is started', () => {
  sent.length = 0;
  const catalog = { cardPresets: ['Farm', 'DISSONANT'], cardPreset: 'Farm', workshopPresets: ['Farm', 'Dissonant'], workshopPreset: 'Farm', upgradePresets: [], tier: 7, updatedAt: now };
  // The last run's status says DISSONANT; the catalog, kept up by the Mac, says Farm.
  const show = (more: Partial<RemoteData> = {}) => render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'none' }, status: { ...status, state: 'stopped' }, catalog, ...more })}><Start /></RemoteContext.Provider>);
  const idle = show();
  unfold(/^Cards/);
  expect(card('Farm').className).toContain('chosen');
  expect(screen.queryByRole('button', { name: 'Set in the game now' })).toBeNull();
  fireEvent.click(card('DISSONANT'));
  unfold(/^Workshop/);
  fireEvent.click(workshop('Dissonant'));
  expect(sent).toEqual([]);
  fireEvent.click(screen.getByRole('button', { name: 'Set in the game now' }));
  expect(sent).toEqual([['setWorkshopPreset', { name: 'Dissonant' }]]);
  // Come back to, the choice is as it was left; and it goes with the start.
  idle.unmount();
  const again = show();
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  expect(sent[1]).toEqual(['start', expect.objectContaining({ kind: 'battle', cards: 'DISSONANT', workshop: 'Dissonant' })]);
  again.unmount();
  // With the Mac away a preset is chosen all the same, and cannot be set.
  const away = show({ agent: { ...agent, online: false } });
  unfold(/^Cards/);
  fireEvent.click(card('DISSONANT'));
  expect((screen.getByRole('button', { name: 'Set in the game now' }) as HTMLButtonElement).disabled).toBe(true);
  away.unmount();
  // A tool too old to say any Workshop preset: no row.
  show({ catalog: { ...catalog, workshopPresets: [] } });
  expect(screen.queryByText(/^Workshop/)).toBeNull();
});

test('what the tool does in the game is switched while it runs, and what the next run is started without is kept apart', () => {
  sent.length = 0;
  const catalog = { cardPresets: ['Farm'], cardPreset: 'Farm', upgradePresets: [], tier: 7, updatedAt: now };
  const doing = { ...status, gems: true, demon: true, buying: false };
  const { unmount } = render(<RemoteContext.Provider value={remote({ agent, status: doing, catalog })}><RunDoes /></RemoteContext.Provider>);
  expect(screen.getByText('Upgrade buying off')).toBeTruthy();
  unfold(/^What the capture does/);
  // The switches say what the tool says it does.
  expect(screen.getByRole('switch', { name: 'collect gems' }).getAttribute('aria-checked')).toBe('true');
  expect(screen.getByRole('switch', { name: 'buy upgrades' }).getAttribute('aria-checked')).toBe('false');
  expect(screen.getByText('buying is off')).toBeTruthy();
  fireEvent.click(screen.getByRole('switch', { name: 'collect gems' }));
  expect(sent).toEqual([['setCollect', { what: 'gems', on: false }]]);
  expect(readWithout()).toEqual([]);
  unmount();

  // With no capture a switch tells nothing to the Mac: it is what the next run is started without.
  sent.length = 0;
  const idle = render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'none' }, catalog })}><Start /></RemoteContext.Provider>);
  expect(screen.getByText('for the next run')).toBeTruthy();
  unfold(/^What the capture does/);
  fireEvent.click(screen.getByRole('switch', { name: 'collect gems' }));
  fireEvent.click(screen.getByRole('switch', { name: 'demon mode' }));
  expect(sent).toEqual([]);
  expect(readWithout()).toEqual(['gems', 'demon']);
  idle.unmount();

  render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'none' }, catalog })}><Start /></RemoteContext.Provider>);
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  expect(sent[0][0]).toBe('start');
  expect((sent[0][1] as { without?: string[] }).without).toEqual(['gems', 'demon']);
});

test('under Upgrades the run says why its preset, and the perks that preset is played with and how they were set', () => {
  const perks = [{ preset: 'Farm', ban: ['x1.80 Coins, but Tower Max Health -70%'], rank: ['Perk Wave Requirement -20.00%', 'x1.15 All Coin Bonuses'] }, { preset: 'Push', rank: ['x1.15 Damage'] }];
  const catalog = { cardPresets: ['Farm'], cardPreset: 'Farm', upgradePresets: ['Farm', 'Push', 'Plain'], upgradePresetPerks: perks, tier: 7, updatedAt: now };
  const doing = { ...status, gems: true, demon: true, buying: true, upgradePreset: 'Farm', upgradePresetWhy: 'the card preset in use is Farm' };
  const row = () => screen.getByRole('button', { name: /^Perks/ }).textContent;
  const farm = render(<RemoteContext.Provider value={remote({ agent, status: { ...doing, perksSet: { preset: 'Farm', done: true } }, catalog })}><RunDoes /></RemoteContext.Provider>);
  expect(screen.getByRole('button', { name: /^Upgrades/ }).textContent).toContain('The card preset in use is Farm');
  expect(row()).toContain('1 banned, 2 ranked');
  expect(row()).toContain('Set as the preset has them');
  // Closed, the lists are not drawn; open, the ranking is in the preset's order.
  expect(document.querySelector('.preset-perks')).toBeNull();
  unfold(/^Perks/);
  expect([...document.querySelectorAll('.preset-perks ul li')].map((each) => each.textContent)).toEqual(['x1.80 Coins, but Tower Max Health -70%']);
  expect([...document.querySelectorAll('.preset-perks ol li')].map((each) => each.textContent)).toEqual(['Perk Wave Requirement -20.00%', 'x1.15 All Coin Bonuses']);
  farm.unmount();

  // A preset that names more than the labs have room for says how many were set, and which wait.
  const some = render(<RemoteContext.Provider value={remote({ agent, status: { ...doing, perksSet: { preset: 'Farm', done: true, banSlots: 3, rankSlots: 1 } }, catalog })}><RunDoes /></RemoteContext.Provider>);
  expect(row()).toContain('1 banned, 1 of 2 ranked');
  expect(row()).toContain('Set as far as the labs allow');
  unfold(/^Perks/);
  expect([...document.querySelectorAll('.preset-perks li.waits')].map((each) => each.textContent)).toEqual(['x1.15 All Coin Bonuses waits for a level of the Auto Pick Ranking lab']);
  some.unmount();

  // What could not all be set is said with its reason.
  const failed = render(<RemoteContext.Provider value={remote({ agent, status: { ...doing, perksSet: { preset: 'Farm', done: false, why: 'the Auto Pick tab did not open' } }, catalog })}><RunDoes /></RemoteContext.Provider>);
  expect(row()).toContain('Not all set: the Auto Pick tab did not open');
  failed.unmount();

  // A setting of another preset's perks says nothing of this one's, and a list the database left out is none.
  const other = render(<RemoteContext.Provider value={remote({ agent, status: { ...doing, upgradePreset: 'Push', perksSet: { preset: 'Farm', done: true } }, catalog })}><RunDoes /></RemoteContext.Provider>);
  expect(row()).toContain('1 ranked');
  expect(row()).toContain('Not set by the capture in this run');
  other.unmount();

  // A preset that names no perks leaves the game's as they are.
  const plain = render(<RemoteContext.Provider value={remote({ agent, status: { ...doing, upgradePreset: 'Plain' }, catalog })}><RunDoes /></RemoteContext.Provider>);
  expect(row()).toContain('as the game has them');
  expect(row()).toContain('Plain names no perks');
  plain.unmount();

  // With no preset to buy by, or a tool from before 2026-12-25, there is no such row.
  const none = render(<RemoteContext.Provider value={remote({ agent, status: { ...doing, upgradePreset: null, upgradePresetWhy: 'the export does not say which card preset is in use' }, catalog })}><RunDoes /></RemoteContext.Provider>);
  expect(screen.queryByRole('button', { name: /^Perks/ })).toBeNull();
  expect(screen.getByRole('button', { name: /^Upgrades/ }).textContent).toContain('The export does not say which card preset is in use');
  none.unmount();
  render(<RemoteContext.Provider value={remote({ agent, status: { ...status, upgradePreset: 'Farm' }, catalog })}><RunDoes /></RemoteContext.Provider>);
  expect(screen.queryByRole('button', { name: /^Perks/ })).toBeNull();
});

test('a run that only watches, or a tool too old to say, is not switched', () => {
  const catalog = { cardPresets: ['Farm'], cardPreset: 'Farm', upgradePresets: [], tier: 7, updatedAt: now };
  const watching = render(<RemoteContext.Provider value={remote({ agent, status: { ...status, driving: false, gems: false, demon: false, buying: false }, catalog })}><RunDoes /></RemoteContext.Provider>);
  unfold(/^What the capture does/);
  expect(screen.getByText('Watching only')).toBeTruthy();
  expect((screen.getByRole('switch', { name: 'collect gems' }) as HTMLButtonElement).disabled).toBe(true);
  watching.unmount();
  render(<RemoteContext.Provider value={remote({ agent, status, catalog })}><RunDoes /></RemoteContext.Provider>);
  unfold(/^What the capture does/);
  expect(screen.getByText('The capture on the Mac is too old')).toBeTruthy();
  expect((screen.getByRole('switch', { name: 'buy upgrades' }) as HTMLButtonElement).disabled).toBe(true);
});

test('a run can be started while an attached tool waits for a battle, but not while one is still launching', () => {
  const catalog = { cardPresets: ['Farm'], cardPreset: 'Farm', upgradePresets: [], tier: 7, updatedAt: now };
  const waiting = render(<RemoteContext.Provider value={remote({ agent, status: { ...status, state: 'starting' }, catalog })}><Start /></RemoteContext.Provider>);
  expect((screen.getByRole('button', { name: 'Start Tier 7' }) as HTMLButtonElement).disabled).toBe(false);
  waiting.unmount();
  render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'starting' }, catalog })}><Start /></RemoteContext.Provider>);
  expect((screen.getByRole('button', { name: 'Start Tier 7' }) as HTMLButtonElement).disabled).toBe(true);
});


test('a Dissonant run says the upgrades and the cards of its own it will have, whatever is chosen for usual battles', () => {
  localStorage.setItem('towercollect.upgradePreset', 'Farm');
  localStorage.setItem('towercollect.startKind', 'dissonant');
  localStorage.setItem('towercollect.dissonant', 'attack');
  const dissonantPresets = { attack: { upgrades: 'No attack', cards: { in: 'DISSONANT', equip: ['Health', 'Slow Aura'] } } };
  const catalog = { cardPresets: ['Farm', 'DISSONANT'], cardPreset: 'Farm', upgradePresets: ['Farm', 'No attack'], dissonantPresets, tier: 7, updatedAt: now };
  render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'none' }, catalog })}><Start roomy /></RemoteContext.Provider>);
  expect(screen.getByText('DISSONANT cards')).toBeTruthy();
  expect(screen.getByText('No attack upgrades')).toBeTruthy();
  expect(screen.getByText(/DISSONANT is set first to Health, Slow Aura/)).toBeTruthy();
  // A tab with none of its own, and the game's own last choice, say so.
  fireEvent.click(screen.getByRole('button', { name: /^Defense/ }));
  expect(screen.getByText(/No upgrade preset is kept for this tab/)).toBeTruthy();
  expect(screen.getByText('Farm upgrades')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'As last time' }));
  expect(screen.getByText('upgrades for the tab')).toBeTruthy();
  // And a usual battle goes by what was chosen.
  fireEvent.click(screen.getByRole('button', { name: 'Battle' }));
  expect(screen.getByText('Farm upgrades')).toBeTruthy();
  expect(screen.getByText('Farm cards')).toBeTruthy();
});

// MARK: - Tournaments

test('a tournament battle is shown by its league, its heat and its rank', () => {
  render(<RemoteContext.Provider value={remote({ agent, status: { ...status, tier: 5, tournament: true, league: 'Gold', heatNextWave: 800, heatConditions: 6, heatChange: 'Knockback Resistance 55 (was 50)', rank: 7 } })}><Live go={() => {}} /></RemoteContext.Provider>);
  expect(screen.getByText('Gold League')).toBeTruthy();
  expect(screen.getByText('5+')).toBeTruthy();
  expect(screen.getByText('Rank 7')).toBeTruthy();
  expect(screen.getByText('heat steps up at wave 800')).toBeTruthy();
  expect(screen.getByText('6 conditions')).toBeTruthy();
});

test('a tournament is asked for from Start: refused while the tool cannot enter one, and asked first when gems may be spent', () => {
  const tournament = { league: 'Gold', highestLeague: 'Gold', joined: false, results: [{ number: 324, date: '2026-12-09T00:00:00.000Z', league: 'Gold', wave: 702, rank: 9 }] };
  // A Wednesday an hour after midnight UTC: a tournament is open.
  vi.useFakeTimers({ now: Date.UTC(2026, 11, 9, 1), toFake: ['Date'] });
  sent.length = 0;
  const cannot = render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'none' }, catalog: { cardPresets: [], upgradePresets: [], tier: 7, tournament, tournamentEntry: false, updatedAt: now } })}><Start /></RemoteContext.Provider>);
  fireEvent.click(screen.getByRole('button', { name: 'Tournament' }));
  expect(screen.getByText('Gold League')).toBeTruthy();
  expect(screen.getByText(/#324: wave 702, rank 9/)).toBeTruthy();
  expect((screen.getByRole('button', { name: 'Enter the tournament' }) as HTMLButtonElement).disabled).toBe(true);
  expect(screen.getByText(/has not said that it can enter a tournament/)).toBeTruthy();
  cannot.unmount();
  render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'none' }, catalog: { cardPresets: [], upgradePresets: [], tier: 7, tournament, tournamentEntry: true, updatedAt: now } })}><Start /></RemoteContext.Provider>);
  // (The kind chosen is kept.) The free ticket only: no question.
  fireEvent.click(screen.getByRole('button', { name: 'Enter the tournament' }));
  expect(sent.at(-1)).toEqual(['start', { kind: 'tournament', when: 'next', on: true, speed: 5 }]);
  // Gems may be spent: asked first, with the most it may cost.
  fireEvent.click(screen.getByRole('button', { name: 'more most gems for a ticket' }));
  fireEvent.click(screen.getByRole('button', { name: 'Enter the tournament' }));
  expect(sent.length).toBe(1);
  expect(screen.getByText(/buy one for up to 10 gems/)).toBeTruthy();
  fireEvent.click(screen.getAllByRole('button', { name: 'Enter the tournament' }).at(-1)!);
  expect(sent.at(-1)).toEqual(['start', { kind: 'tournament', when: 'next', on: true, speed: 5, ticketGems: 10 }]);
  vi.useRealTimers();
});

test('a tournament asked for while none is open is asked about first', () => {
  const tournament = { league: 'Gold', highestLeague: 'Gold', joined: false, results: [] };
  // A Monday: the next opens on Wednesday.
  vi.useFakeTimers({ now: Date.UTC(2026, 11, 14, 12), toFake: ['Date'] });
  localStorage.clear();
  sent.length = 0;
  render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'none' }, catalog: { cardPresets: [], upgradePresets: [], tier: 7, tournament, tournamentEntry: true, updatedAt: now } })}><Start /></RemoteContext.Provider>);
  fireEvent.click(screen.getByRole('button', { name: 'Tournament' }));
  expect(screen.getByText('No tournament open')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Enter the tournament' }));
  expect(sent.length).toBe(0);
  expect(screen.getByText(/No tournament is open now: the next opens in .*Ask for one anyway\?/)).toBeTruthy();
  fireEvent.click(screen.getAllByRole('button', { name: 'Enter the tournament' }).at(-1)!);
  expect(sent.at(-1)?.[0]).toBe('start');
  vi.useRealTimers();
});

test('History says a tournament battle\'s league and rank', () => {
  const battle = { id: 1, tier: 5, firstWave: 1, lastWave: 771, rows: 700, skipped: 0, began: now - 3_600_000, lastAt: now, endedAt: 771, endedBy: 'Boss', gems: 0, upgradeLevels: 0, upgradeCost: 0, tournament: true, league: 'Gold', rank: 7 };
  render(<RemoteContext.Provider value={remote({ agent, history: [{ id: 'r', folders: ['r'], started: now - 3_600_000, lastAt: now, restarts: 0, live: false, battles: [battle] }], historyLoaded: true })}><HistoryAlone /></RemoteContext.Provider>);
  expect(screen.getByText(/Gold League · wave 771/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: /Gold League/ }));
  expect(screen.getByText(/Ended at wave 771 by Boss · Gold League, rank 7/)).toBeTruthy();
});

test('every wave is switched on from Live, and said why it is lean', () => {
  sent.length = 0;
  render(<RemoteContext.Provider value={remote({ agent, status: { ...status, collect: 'lean', collectWhy: 'lean: a full film every 50 waves: Tier 7, build 1320 has 9 battles recorded in full' } })}><Live go={() => {}} /></RemoteContext.Provider>);
  fireEvent.click(screen.getByRole('button', { name: /More controls/ }));
  expect(screen.getByText(/9 battles recorded in full/)).toBeTruthy();
  fireEvent.click(screen.getByRole('switch', { name: 'every wave' }));
  expect(sent.at(-1)).toEqual(['setCollection', { name: 'full' }]);
});

test('every wave can be forced when auto has chosen full: the switch shows what was asked', () => {
  sent.length = 0;
  render(<RemoteContext.Provider value={remote({ agent, status: { ...status, collect: 'full', collectAsked: 'auto', collectWhy: 'every wave: Tier 7, build 1320 has 1 of 3 battles recorded in full' } })}><Live go={() => {}} /></RemoteContext.Provider>);
  fireEvent.click(screen.getByRole('button', { name: /More controls/ }));
  const everyWave = screen.getByRole('switch', { name: 'every wave' });
  expect(everyWave.getAttribute('aria-checked')).toBe('false');
  fireEvent.click(everyWave);
  expect(sent.at(-1)).toEqual(['setCollection', { name: 'full' }]);
});

test('auto-restart is greyed on Live while battles are queued, and says why', () => {
  const queue = { entries: [{ id: 'a', start: { kind: 'battle' as const, tier: 9 } }], next: 'a', waiting: null };
  render(<RemoteContext.Provider value={remote({ agent: { ...agent, plans: { queue } }, status: { ...status, autoRestart: false } })}><Live go={() => {}} /></RemoteContext.Provider>);
  unfold(/^More controls/);
  expect((screen.getByRole('switch', { name: 'auto-restart' }) as HTMLButtonElement).disabled).toBe(true);
  expect(screen.getByText('Off while battles are queued')).toBeTruthy();
});

test('Start says what its button starts and what each preset stands at, and takes the tier by the keys', () => {
  const catalog = { cardPresets: ['Farm', 'Push'], cardPreset: 'Farm', upgradePresets: ['Push'], tier: 7, updatedAt: now };
  render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'none' }, catalog })}><Start roomy expect={(tier) => <p>expect {tier}</p>} /></RemoteContext.Provider>);
  // Nothing has to be unfolded to see what the run is started with: a closed row says it.
  expect(screen.getByRole('switch', { name: 'auto-restart' })).toBeTruthy();
  expect(screen.getByRole('button', { name: /^Cards/ }).textContent).toContain('Farm');
  expect(screen.getByRole('button', { name: /^What the capture does/ }).textContent).toContain('all on');
  // One is open at a time.
  unfold(/^Cards/);
  expect(document.querySelector('.choices.cards')).toBeTruthy();
  unfold(/^Upgrades/);
  expect(document.querySelector('.choices.cards')).toBeNull();
  const summary = () => screen.getByLabelText('what the button starts').textContent;
  expect(summary()).toContain('Tier 7');
  expect(summary()).toContain('Farm cards');
  // (Upgrades bought by the cards are the usual thing: only another preset is said.)
  expect(summary()).not.toContain('upgrades');
  expect(screen.getByText('expect 7')).toBeTruthy();
  // The arrows a tier up and down; a number typed is the tier.
  const tier = screen.getByRole('group', { name: 'tier' });
  fireEvent.keyDown(tier, { key: 'ArrowRight' });
  expect(screen.getByRole('button', { name: 'Start Tier 8' })).toBeTruthy();
  fireEvent.keyDown(tier, { key: '1' });
  fireEvent.keyDown(tier, { key: '2' });
  expect(screen.getByRole('button', { name: 'Start Tier 12' })).toBeTruthy();
  expect(screen.getByText('expect 12')).toBeTruthy();
  // A preset chosen beside it is in the line at once.
  fireEvent.click(within(document.querySelector('.choices.upgrades') as HTMLElement).getByRole('button', { name: /^Push/ }));
  expect(summary()).toContain('Push upgrades');
});

test('Start is as it was left when the app is opened again: its tier, auto-restart and game speed', () => {
  const idle = () => remote({ agent: { ...agent, capture: 'none' }, catalog: { cardPresets: [], upgradePresets: [], tier: 1, updatedAt: now } });
  sent.length = 0;
  // Nothing kept, and no capture to read them from: what the tool last said (Tier 1), auto-restart on.
  const first = render(<RemoteContext.Provider value={idle()}><Start roomy /></RemoteContext.Provider>);
  expect(screen.getByRole('button', { name: 'Start Tier 1' })).toBeTruthy();
  for (let step = 0; step < 6; step += 1) fireEvent.click(screen.getByRole('button', { name: 'more tier' }));
  fireEvent.click(screen.getByRole('switch', { name: 'auto-restart' }));
  // (No faster than a battle begins, x5.0: with the speed perk the tool goes on to the game's top by itself.)
  expect((screen.getByRole('button', { name: 'more game speed' }) as HTMLButtonElement).disabled).toBe(true);
  fireEvent.click(screen.getByRole('button', { name: 'less game speed' }));
  first.unmount();
  // Opened again, with the tool (a viewer of past runs) still saying Tier 1.
  render(<RemoteContext.Provider value={idle()}><Start roomy /></RemoteContext.Provider>);
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  expect(sent.at(-1)).toEqual(['start', { kind: 'battle', tier: 7, when: 'next', on: false, speed: 4.5 }]);
});

test('what was chosen on Start stands over what a run that has ended was left with', () => {
  // The agent keeps the last run's status, as stopped, until the next run: its speed is the x6.1 the speed perk
  // took it to, which no battle begins at. (On 2026-12-25 the phone started "Tier 7, Game speed x6" from one.)
  const ended = () => remote({ agent: { ...agent, capture: 'none' }, status: { ...status, state: 'stopped', autoRestart: true, gameSpeed: 6.1 }, catalog: { cardPresets: [], upgradePresets: [], tier: 7, updatedAt: now } });
  sent.length = 0;
  const first = render(<RemoteContext.Provider value={ended()}><Start roomy /></RemoteContext.Provider>);
  fireEvent.click(screen.getByRole('switch', { name: 'auto-restart' }));
  fireEvent.click(screen.getByRole('button', { name: 'less game speed' }));
  first.unmount();
  render(<RemoteContext.Provider value={ended()}><Start roomy /></RemoteContext.Provider>);
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  expect(sent.at(-1)).toEqual(['start', { kind: 'battle', tier: 7, when: 'next', on: false, speed: 4.5 }]);
});

test('Start remembers the auto-restart a capture was left with, turned off on the dashboard, and not the speed it stands at', () => {
  const running = remote({ agent, status: { ...status, autoRestart: false, gameSpeed: 4 } });
  render(<RemoteContext.Provider value={running}><Start roomy /></RemoteContext.Provider>).unmount();
  sent.length = 0;
  render(<RemoteContext.Provider value={remote({ agent: { ...agent, capture: 'none' }, catalog: { cardPresets: [], upgradePresets: [], tier: 7, updatedAt: now } })}><Start roomy /></RemoteContext.Provider>);
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  // (x4 may be the governor's step down, or on its way to Demon Mode's x1: what Start had chosen stands.)
  expect(sent.at(-1)).toEqual(['start', { kind: 'battle', tier: 7, when: 'next', on: false, speed: 5 }]);
});

test('an event that was opened stays open as others come and the oldest go', async () => {
  const { Events } = await import('./Live');
  const long = (name: string) => `✦ perks: ${name} ` + 'x'.repeat(120);
  const event = (wave: number, text: string) => ({ wave, kind: 'game' as const, text });
  // The list is of the newest few: one comes at its head, and the last goes.
  const first = [event(30, long('three')), event(20, long('two')), event(10, long('one'))];
  const { rerender } = render(<Events events={first} />);
  fireEvent.click(screen.getByRole('button', { name: long('two') }));
  rerender(<Events events={[event(40, long('four')), ...first.slice(0, 2)]} />);
  expect(screen.getByRole('button', { name: long('two') }).getAttribute('aria-expanded')).toBe('true');
  expect(screen.getByRole('button', { name: long('three') }).getAttribute('aria-expanded')).toBe('false');
});

test('the totals are of whole cells, as the widget says them', () => {
  // (A battle that runs past midnight has its cells shared between the two days.)
  render(<TotalsCard widget={{ ...widget, today: { ...widget.today, cells: 412.37 } }} now={now} />);
  expect(screen.getByText('412')).toBeTruthy();
});

test('a long event is folded to two lines and opened by a press; a short one is said whole', async () => {
  const { Events } = await import('./Live');
  const long = '✦ perks: 14 kinds listed; new: x1.79 max health; Free upgrade chance for all +5.60%; x1.29 Defense Absolute; x1.91 coins, but tower max health -70.0%; Orbs +1';
  render(<Events events={[{ wave: 1198, kind: 'game', text: long }, { wave: 1204, kind: 'game', text: '◆ +6 gems from the ad gems (132 now)' }]} />);
  const folded = screen.getByRole('button', { name: long });
  expect([folded.className, folded.getAttribute('aria-expanded')]).toEqual(['said folded', 'false']);
  expect(screen.queryByRole('button', { name: /gems from the ad gems/ })).toBeNull();
  fireEvent.click(folded);
  expect([folded.className, folded.getAttribute('aria-expanded')]).toEqual(['said', 'true']);
});

test('Start says on battery that a closed lid stops the farm, and nothing on the mains', () => {
  const on = (power: { onBattery: boolean; charge: number | null }) => render(<RemoteContext.Provider value={remote({ agent: { ...agent, power } })}><Start /></RemoteContext.Provider>);
  const battery = on({ onBattery: true, charge: 58 });
  expect(screen.getByText(/on battery at 58%\. With its lid closed it sleeps/)).toBeTruthy();
  battery.unmount();
  on({ onBattery: false, charge: 100 });
  expect(screen.queryByText(/on battery/)).toBeNull();
});

test('Start says what the battle in hand is earning before it is ended, and not where it is left to end', () => {
  localStorage.setItem('towercollect.startKind', 'battle');
  render(<RemoteContext.Provider value={remote({ agent, status: { ...status, coinsPerHour: 9.31e9 } })}><Start /></RemoteContext.Provider>);
  expect(screen.queryByText(/is earning/)).toBeNull();
  fireEvent.click(screen.getByRole('button', { name: 'End it now' }));
  expect(screen.getByText(/is earning 9\.31B an hour/)).toBeTruthy();
});

test('Start says under the tab chosen what a Dissonant run is worth', () => {
  localStorage.setItem('towercollect.startKind', 'dissonant');
  localStorage.setItem('towercollect.dissonant', 'utility');
  localStorage.setItem('towercollect.startTier', '7');
  const account = { exportedAt: now, dissonant: [{ tier: 7, tab: 'utility' as const, wave: 2423, boost: 1.572, rows: [{ wave: 3000, gain: 0.1623, days: 2.1 }] }] };
  render(<RemoteContext.Provider value={remote({ agent, catalog: { cardPresets: [], cardPreset: null, upgradePresets: [], tier: 7, updatedAt: now, account } })}><Start /></RemoteContext.Provider>);
  expect(screen.getByText(/Best so far: wave 2,423, for x1\.57 coins/)).toBeTruthy();
  expect(screen.getByText('+16% coins')).toBeTruthy();
});

test('the phone keeps History to some runs from a sheet, says how many, and lets go in one press', () => {
  const now = Date.now(), made = (id: string, tier: number, coinsValue: number) => ({ id, folders: [id], started: now - 3_600_000, lastAt: now, restarts: 0, live: false, battles: [{ id: 1, tier, firstWave: 1, lastWave: 900, rows: 1, skipped: 0, began: now - 3_600_000, lastAt: now, coins: `${coinsValue}`, coinsValue, gems: 0, upgradeLevels: 0, upgradeCost: 0 }] });
  const { container } = render(<RemoteContext.Provider value={remote({ agent, history: [made('a', 7, 10), made('b', 9, 30), made('c', 7, 20)], historyLoaded: true })}><HistoryAlone /></RemoteContext.Provider>);
  const rows = () => [...container.querySelectorAll('.run-head strong')].map((each) => each.textContent);
  fireEvent.click(screen.getByRole('button', { name: 'Filter and sort' }));
  fireEvent.change(screen.getByLabelText('Tier', { selector: 'select' }), { target: { value: '7' } });
  fireEvent.change(screen.getByLabelText('Order', { selector: 'select' }), { target: { value: 'coins' } });
  fireEvent.click(screen.getByRole('button', { name: 'Show 2 runs' }));
  expect(rows()).toEqual(['20', '10']);
  expect(screen.getByText('2 of 3 runs · Tier 7 · most coins')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Clear' }));
  expect(rows()).toEqual(['30', '20', '10']);
  window.localStorage.clear();
});

test('the wave the Dissonant run in hand is ended at is changed while it runs, and no other battle has one', () => {
  sent.length = 0;
  const run = { ...status, tier: 7, wave: 3200, dissonant: 'Attack', tournament: false, gems: true, demon: true, buying: true };
  const catalog = { cardPresets: [], upgradePresets: [], updatedAt: now } as unknown as NonNullable<RemoteData['catalog']>;
  const page = (more: object) => render(<RemoteContext.Provider value={remote({ agent, status: { ...run, ...more }, catalog })}><RunDoes /></RemoteContext.Provider>);
  const off = page({});
  fireEvent.click(screen.getByRole('switch', { name: 'end at a wave' }));
  expect(sent).toEqual([['setEndWave', { endWave: 5000 }]]);
  off.unmount();
  sent.length = 0;
  const on = page({ endWave: 5000 });
  expect((screen.getByLabelText('end wave') as HTMLInputElement).value).toBe('5000');
  // Sent as the field is left, and not for each figure typed on the way.
  const typed = screen.getByLabelText('end wave');
  fireEvent.change(typed, { target: { value: '4000' } });
  expect(sent).toEqual([]);
  fireEvent.blur(typed);
  expect(sent).toEqual([['setEndWave', { endWave: 4000 }]]);
  fireEvent.click(screen.getByRole('switch', { name: 'end at a wave' }));
  expect(sent.at(-1)).toEqual(['setEndWave', {}]);
  on.unmount();
  for (const other of [{ dissonant: null }, { tournament: true }]) {
    const farm = page(other);
    expect(screen.queryByText('End at a wave')).toBeNull();
    farm.unmount();
  }
});
